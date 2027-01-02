import Foundation
import Combine
import Network
import Darwin

@MainActor final class LocalBedBridge: ObservableObject {
    static let shared = LocalBedBridge()
    @Published private(set) var status = "Starting local bridge"
    @Published private(set) var url = "Connect this iPad to home Wi-Fi"
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "BergerClimate360.HTTP")
    private let token: String
    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "bridge.token") { token = saved }
        else {
            token = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
            defaults.set(token, forKey: "bridge.token")
        }
    }
    func start() {
        guard listener == nil else { refreshURL(); return }
        do {
            let server = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: 8080)!)
            server.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            server.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .ready: self?.status = "Ready while this app stays open"; self?.refreshURL()
                    case .failed(let error): self?.status = error.localizedDescription; self?.listener = nil
                    default: break
                    }
                }
            }
            listener = server
            server.start(queue: queue)
            refreshURL()
        } catch { status = error.localizedDescription }
    }
    func refreshURL() {
        if let address = wifiAddress() { url = "http://\(address):8080/?key=\(token)" }
        else { url = "Connect this iPad to home Wi-Fi" }
    }
    private func wifiAddress() -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var item = first
        while let current = item {
            let entry = current.pointee
            if String(cString: entry.ifa_name) == "en0", let address = entry.ifa_addr,
               address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            item = entry.ifa_next
        }
        return nil
    }
    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }
    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] chunk, _, complete, error in
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                var data = buffer
                if let chunk { data.append(chunk) }
                guard data.count <= 65_536, error == nil else { self.reply(connection, code: 413, data: Data(), type: "text/plain"); return }
                if let range = data.range(of: Data("\r\n\r\n".utf8)) {
                    let header = String(decoding: data[..<range.lowerBound], as: UTF8.self)
                    let length = header.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
                        .flatMap { Int($0.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") } ?? 0
                    guard length >= 0, length <= 32_768 else { self.reply(connection, code: 413, data: Data(), type: "text/plain"); return }
                    if data.count >= range.upperBound + length {
                        self.route(connection, header: header, body: Data(data[range.upperBound..<(range.upperBound + length)]))
                        return
                    }
                }
                if complete { connection.cancel() }
                else { self.receive(connection, buffer: data) }
            }
        }
    }
    private struct Command: Decodable { let key: String; let args: [String] }
    private func route(_ connection: NWConnection, header: String, body: Data) {
        guard let line = header.components(separatedBy: "\r\n").first else { reply(connection, code: 400, data: Data(), type: "text/plain"); return }
        let parts = line.split(separator: " ")
        guard parts.count >= 2, let url = URLComponents(string: "http://ipad" + String(parts[1])) else {
            reply(connection, code: 400, data: Data(), type: "text/plain"); return
        }
        let path = url.path == "/" ? "index.html" : String(url.path.dropFirst())
        if path == "api/status" || path == "api/command" {
            guard url.queryItems?.first(where: { $0.name == "key" })?.value == token else {
                json(connection, code: 403, ["error": "Invalid bridge key"]); return
            }
            if path == "api/status", parts[0] == "GET" { json(connection, code: 200, snapshot()); return }
            if path == "api/command", parts[0] == "POST",
               let command = try? JSONDecoder().decode(Command.self, from: body) {
                guard BedBluetoothManager.shared.connected else { json(connection, code: 409, ["error": "Bed is disconnected"]); return }
                guard execute(command) else { json(connection, code: 400, ["error": "Invalid command"]); return }
                json(connection, code: 202, ["status": "queued"]); return
            }
            json(connection, code: 400, ["error": "Bad request"]); return
        }
        let types = ["index.html": "text/html; charset=utf-8", "style.css": "text/css; charset=utf-8",
                     "protocol.js": "text/javascript; charset=utf-8", "controller.js": "text/javascript; charset=utf-8",
                     "dashboard.js": "text/javascript; charset=utf-8", "manifest.webmanifest": "application/manifest+json",
                     "icon.svg": "image/svg+xml"]
        guard parts[0] == "GET", let type = types[path],
              let file = Bundle.main.url(forResource: path, withExtension: nil, subdirectory: "docs")
                ?? Bundle.main.url(forResource: path, withExtension: nil),
              let data = try? Data(contentsOf: file) else {
            reply(connection, code: 404, data: Data(), type: "text/plain"); return
        }
        reply(connection, code: 200, data: data, type: type)
    }
    private func execute(_ command: Command) -> Bool {
        let a = command.args
        let side: (String) -> Bool = { ["left", "right"].contains($0) }
        let level: (String) -> Bool = { ["off", "low", "medium", "high"].contains($0) }
        let bed = BedBluetoothManager.shared
        switch command.key {
        case "PSNS" where a.count == 2 && side(a[0]):
            guard let n = Int(a[1]), (5...100).contains(n), n.isMultiple(of: 5) else { return false }
            bed.send("PSNS", a[0], a[1])
        case "SNCG", "THPG", "CLPG" where a.count == 1 && side(a[0]):
            bed.send(command.key, a[0])
        case "FWTS" where a.count == 3 && side(a[0]) && level(a[1]):
            guard let minutes = Int(a[2]), (0...360).contains(minutes) else { return false }
            bed.send("FWTS", a[0], a[1], a[2])
        case "THMS", "CLMS" where a.count == 3 && side(a[0]):
            guard a[1] == "off" || a[1].hasPrefix("cooling_pull_") || a[1].hasPrefix("heating_push_"),
                  let minutes = Int(a[2]), (0...600).contains(minutes) else { return false }
            bed.send(command.key, a[0], a[1], a[2])
        case "ACTS" where a.count == 3 && side(a[0]) && ["head", "foot"].contains(a[1]) && ["0", "100"].contains(a[2]):
            bed.beginMovementHold(BedSide(rawValue: a[0])!, actuator: a[1], up: a[2] == "100")
        case "ACSP" where a.count == 3 && side(a[0]) && ["flat", "zero_g", "snore", "watch_tv", "read"].contains(a[1]) && a[2] == "0":
            bed.send("ACSP", a[0], a[1], a[2])
        case "UBLS" where a.count == 2 && level(a[0]):
            guard let minutes = Int(a[1]), (0...360).contains(minutes) else { return false }
            bed.send("UBLS", a[0], a[1])
        case "ACHA" where a.isEmpty: bed.releaseMovementOrStop()
        default: return false
        }
        return true
    }
    private func snapshot() -> [String: Any] {
        let bed = BedBluetoothManager.shared
        func side(_ visual: SideVisualState, _ state: SideState) -> [String: Any] {
            ["mode": visual.mode.rawValue, "level": visual.intensity.rawValue, "foot": visual.foot.rawValue,
             "footEnd": visual.footUntil?.timeIntervalSince1970 ?? 0, "known": visual.known,
             "footKnown": visual.footKnown, "tempKnown": visual.tempKnown,
             "head": visual.head as Any? ?? NSNull(), "footPosition": visual.footPosition as Any? ?? NSNull(),
             "reading": state.firmness.map { $0 as Any } ?? NSNull(),
             "backend": state.thermalBackend.map { $0 as Any } ?? NSNull()]
        }
        return ["connected": bed.connected, "status": bed.status,
                "movementStatus": bed.movementStatus,
                "left": side(bed.visual.left, bed.state.left),
                "right": side(bed.visual.right, bed.state.right),
                "light": bed.visual.light?.rawValue as Any? ?? NSNull(),
                "head": bed.visual.head as Any? ?? NSNull(), "baseFoot": bed.visual.foot as Any? ?? NSNull(),
                "checked": bed.visual.lastPressureCheck?.timeIntervalSince1970 ?? 0]
    }
    private func json(_ connection: NWConnection, code: Int, _ object: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        reply(connection, code: code, data: data, type: "application/json")
    }
    private func reply(_ connection: NWConnection, code: Int, data: Data, type: String) {
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden", 404: "Not Found",
                      409: "Conflict", 413: "Payload Too Large"][code] ?? "Error"
        let header = "HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(data.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        var bytes = Data(header.utf8); bytes.append(data)
        connection.send(content: bytes, completion: .contentProcessed { _ in connection.cancel() })
    }
}
