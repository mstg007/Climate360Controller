import CoreBluetooth
import Foundation
import Combine

enum BedSetupPhase: String, Equatable {
    case starting = "Starting Bluetooth"
    case searching = "Searching"
    case connecting = "Bluetooth connecting"
    case discovering = "Discovering services"
    case securing = "Securing Bluetooth connection"
    case subscribing = "Enabling notifications"
    case verifying = "Verifying bed response"
    case ready = "Ready for control"
    case failed = "Connection needs attention"
}

@MainActor final class BedBluetoothManager: NSObject, ObservableObject {
    static let shared = BedBluetoothManager()
    @Published var connected = false
    @Published private(set) var hasSavedBed = UserDefaults.standard.string(forKey: "climate360.peripheralID") != nil
    @Published var status = "Starting Bluetooth…"
    @Published private(set) var setupPhase: BedSetupPhase = .starting
    @Published var state = BedState()
    @Published var visual = BedVisualState()
    @Published var log: [BLELogEntry] = []
    @Published var simulation = false
    @Published var lastError: String?
    @Published private(set) var movementStatus = ""
    @Published private(set) var movementSide: BedSide?
    @Published private(set) var movementActuator: String?
    var writeDelay: TimeInterval = 0.1
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var bamkey: CBCharacteristic?
    private var auth: CBCharacteristic?
    private var notifyCharacteristics: [CBUUID: CBCharacteristic] = [:]
    private var notificationQueue: [CBUUID] = []
    private var activeNotificationUUID: CBUUID?
    private var bamkeyNotificationsReady = false
    private var authSecurityRetries = 0
    private var bamkeySecurityRetries = 0
    private var bamkeyReadSecurityRetries = 0
    private var transportReady = false
    private var verificationPending = false
    private var suppressReconnect = false
    private var failedConnectAttempts = 0
    private var session: Data?
    private var ready = false
    private var queue: [String] = []
    private var busy = false
    private var writingFrame = false
    private var urgentStopRequested = false
    private var heldMovementCommand: String?
    private var heldMovementWasSent = false
    private var movementAccepted: Bool?
    private var movementSafetyTask: Task<Void, Never>?
    private var commandGeneration = 0
    private var currentCommand: String?
    private var awaitingReply = false
    private var readBuffer = Data()
    private var readbackActive = false
    private var hintTimeout: Task<Void, Never>?
    private let savedID = "climate360.peripheralID"
    private var restoredPeripheral = false

    private override init() {
        super.init()
        #if targetEnvironment(simulator)
        simulation = true
        status = "Simulator preview"
        #else
        central = CBCentralManager(delegate: self, queue: nil, options: [
            CBCentralManagerOptionRestoreIdentifierKey: "Climate360CentralRestore"
        ])
        if hasSavedBed { status = "Reconnecting..." }
        #endif
    }
    func append(_ direction: String, _ detail: String) {
        log.append(BLELogEntry(direction: direction, detail: detail))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }
    private func transition(_ phase: BedSetupPhase, _ message: String) {
        setupPhase = phase
        status = message
        append("STATE", "\(phase.rawValue): \(message)")
    }
    private func errorDetail(_ operation: String, _ uuid: CBUUID?, _ error: Error) -> String {
        let value = error as NSError
        return "\(operation) \(uuid?.uuidString ?? "-"): domain=\(value.domain) code=\(value.code) description=\(value.localizedDescription)"
    }
    private func isSecurityError(_ error: Error) -> Bool {
        let value = error as NSError
        return value.domain == CBATTErrorDomain && [
            CBATTError.Code.insufficientAuthentication.rawValue,
            CBATTError.Code.insufficientEncryption.rawValue,
            CBATTError.Code.insufficientEncryptionKeySize.rawValue
        ].contains(value.code)
    }
    private func failSetup(_ message: String, peripheral device: CBPeripheral? = nil) {
        append("ERROR", message)
        reset(message)
        setupPhase = .failed
        lastError = message
        restoredPeripheral = false
        if let device = device ?? peripheral {
            suppressReconnect = device.state != .disconnected
            peripheral = nil
            device.delegate = nil
            if device.state != .disconnected { central.cancelPeripheralConnection(device) }
        }
    }
    func retryConnection() {
        guard !simulation, central.state == .poweredOn else { return }
        suppressReconnect = false
        failedConnectAttempts = 0
        if hasSavedBed { reconnectSaved() } else { scan() }
    }
    func exportDiagnostics() throws -> URL {
        let lines = log.map { item in
            var detail = item.detail
            detail = detail.replacingOccurrences(of: "(?i)\\b[0-9a-f]{32,}\\b", with: "[hex redacted]", options: .regularExpression)
            detail = detail.replacingOccurrences(of: "(?i)(?:\\b[0-9a-f]{2}\\s+){7,}[0-9a-f]{2}\\b", with: "[hex redacted]", options: .regularExpression)
            detail = detail.replacingOccurrences(of: "(?i)(key=)[^\\s&]+", with: "$1[redacted]", options: .regularExpression)
            return "\(item.date.formatted(.iso8601)) \(item.direction) \(detail)"
        }
        let report = (["Berger Climate360 BLE diagnostics", "Setup phase: \(setupPhase.rawValue)", "Status: \(status)", "Auth/session bytes and long hex values are redacted.", ""] + lines).joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Berger-BLE-Diagnostics.txt")
        try report.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    func scan() {
        guard !simulation, central.state == .poweredOn else { return }
        transition(.searching, "Scanning for \(FuzionConstants.localName)…")
        central.scanForPeripherals(withServices: [FuzionConstants.service], options: nil)
    }
    private func reconnectSaved() {
        guard let raw = UserDefaults.standard.string(forKey: savedID), let id = UUID(uuidString: raw) else { scan(); return }
        if restoredPeripheral {
            if let peripheral {
                transition(.connecting, "Reconnecting restored bed…")
                if peripheral.state == .disconnected { central.connect(peripheral, options: nil) }
                else if peripheral.state == .connected { transition(.discovering, "Discovering Fuzion service…"); peripheral.discoverServices([FuzionConstants.service]) }
            } else { restoredPeripheral = false; reconnectSaved() }
            return
        }
        transition(.connecting, "Reconnecting...")
        if let found = central.retrievePeripherals(withIdentifiers: [id]).first { connect(found) }
        else { transition(.failed, "Saved bed unavailable. Retry nearby or forget it to pair again.") }
    }
    private func connect(_ device: CBPeripheral) {
        central.stopScan()
        peripheral = device
        device.delegate = self
        suppressReconnect = false
        failedConnectAttempts = 0
        transition(.connecting, hasSavedBed ? "Reconnecting..." : "Connecting…")
        if device.state == .connected { transition(.discovering, "Discovering Fuzion service…"); device.discoverServices([FuzionConstants.service]) }
        else if device.state != .connecting { central.connect(device, options: nil) }
    }
    func forgetBed() {
        if let peripheral {
            suppressReconnect = true
            central?.cancelPeripheralConnection(peripheral)
        }
        UserDefaults.standard.removeObject(forKey: savedID)
        hasSavedBed = false
        restoredPeripheral = false
        peripheral = nil
        reset("Ready to pair")
        scan()
    }
    private func reset(_ message: String) {
        connected = false; ready = false; bamkey = nil; auth = nil; session = nil
        notifyCharacteristics.removeAll(); notificationQueue.removeAll(); activeNotificationUUID = nil
        bamkeyNotificationsReady = false; authSecurityRetries = 0; bamkeySecurityRetries = 0; bamkeyReadSecurityRetries = 0
        transportReady = false; verificationPending = false
        readbackActive = false
        queue.removeAll(); busy = false; writingFrame = false; urgentStopRequested = false
        heldMovementCommand = nil; heldMovementWasSent = false
        movementAccepted = nil
        movementSafetyTask?.cancel(); movementSafetyTask = nil
        movementStatus = "Bed disconnected"; movementSide = nil; movementActuator = nil
        commandGeneration += 1; currentCommand = nil; awaitingReply = false; readBuffer.removeAll()
        hintTimeout?.cancel(); status = message
        visual = BedVisualState()
    }
    func send(_ key: String, _ args: String...) {
        do { enqueue(try FuzionProtocolCodec.command(key, args)) }
        catch { lastError = error.localizedDescription }
    }
    private func enqueue(_ text: String) {
        guard simulation || ready else { lastError = "Bed is not authenticated and ready"; return }
        queue.append(text)
        pump()
    }
    private func pump() {
        guard !busy, !queue.isEmpty else { return }
        // Once a held move has been transmitted, keep the channel free for its stop.
        if heldMovementCommand != nil, heldMovementWasSent { return }
        busy = true
        writingFrame = true
        commandGeneration += 1
        let generation = commandGeneration
        let text = queue.removeFirst()
        currentCommand = text
        if text.hasPrefix("ACTS "), heldMovementCommand != text {
            currentCommand = nil; busy = false; writingFrame = false
            append("MOVE", "Discarded movement after button release")
            pump()
            return
        }
        if simulation {
            append("SIM TX", text)
            currentCommand = nil; busy = false; writingFrame = false; pump(); return
        }
        guard transportReady, let peripheral, let bamkey else { currentCommand = nil; busy = false; writingFrame = false; lastError = "Connection lost"; return }
        let frame = FuzionProtocolCodec.frame(text)
        let chunkSize = max(1, peripheral.maximumWriteValueLength(for: .withoutResponse))
        Task { @MainActor in
            for start in stride(from: 0, to: frame.count, by: chunkSize) {
                guard transportReady, generation == commandGeneration else { return }
                let chunk = frame.subdata(in: start..<min(start + chunkSize, frame.count))
                append("TX", "\(bamkey.uuid): \(FuzionProtocolCodec.hex(chunk))  [\(text)]")
                peripheral.writeValue(chunk, for: bamkey, type: .withoutResponse)
                if text.hasPrefix("ACTS "), !heldMovementWasSent {
                    heldMovementWasSent = true
                    movementStatus = "Move command sent; release to request stop"
                    append("MOVE", "\(text): frame started")
                    movementSafetyTask?.cancel()
                    movementSafetyTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        if !Task.isCancelled, heldMovementCommand == text, heldMovementWasSent {
                            movementStatus = "Safety stop requested after 3 seconds"
                            append("MOVE", "Safety stop requested after 3-second hold")
                            stopMovement(preserveMoveResult: true)
                        }
                    }
                }
                if start + chunkSize < frame.count { try? await Task.sleep(nanoseconds: 50_000_000) }
            }
            writingFrame = false
            if urgentStopRequested { preemptForStop(); return }
            awaitingReply = true
            hintTimeout?.cancel()
            hintTimeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled && awaitingReply && generation == commandGeneration {
                    let message = "No bed response for \(text)"
                    if verificationPending { failSetup(message) }
                    else {
                        if text.hasPrefix("ACTS ") || text.hasPrefix("ACHA") { movementStatus = "No bed acknowledgement; check the base" }
                        lastError = message; finishCommand()
                    }
                }
            }
        }
    }
    private func finishCommand() {
        hintTimeout?.cancel(); awaitingReply = false; readBuffer.removeAll(); readbackActive = false
        let generation = commandGeneration
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, writeDelay) * 1_000_000_000))
            guard generation == commandGeneration else { return }
            currentCommand = nil; busy = false; pump()
        }
    }
    func rawHex(_ hex: String) {
        do {
            let data = try FuzionProtocolCodec.data(hex: hex)
            guard ready, let peripheral, let bamkey else { throw FuzionCodecError.invalidCommand }
            guard !busy else { lastError = "Wait for current command"; return }
            let size = max(1, peripheral.maximumWriteValueLength(for: .withoutResponse))
            for offset in stride(from: 0, to: data.count, by: size) {
                let chunk = data.subdata(in: offset..<min(offset + size, data.count))
                peripheral.writeValue(chunk, for: bamkey, type: .withoutResponse)
                append("TX RAW", "\(bamkey.uuid): \(FuzionProtocolCodec.hex(chunk))")
            }
        } catch { lastError = error.localizedDescription }
    }
    func setClimate(_ side: BedSide, mode: ClimateMode, intensity: Intensity, minutes: Int = 120) {
        let backend = side == .left ? state.left.thermalBackend : state.right.thermalBackend
        guard mode == .off || backend != nil else { lastError = "Thermal module has not been identified"; return }
        if mode == .warm && backend != "heidi" { lastError = "Heating requires a core thermal module"; return }
        let key = backend == "frosty" ? "CLMS" : "THMS"
        let level = intensity == .medium ? "med" : intensity.rawValue
        let raw = mode == .off ? "off" : (mode == .warm ? "heating_push_" : "cooling_pull_") + level
        append("TEMP", "Requested \(side.rawValue) \(mode.rawValue) \(intensity.rawValue) via \(key)")
        send(key, side.rawValue, raw, String(mode == .off ? 0 : minutes))
    }
    func setFootWarmer(_ side: BedSide, _ level: Intensity, minutes: Int = 120) {
        send("FWTS", side.rawValue, level.rawValue, String(level == .off ? 0 : min(minutes, 360)))
    }
    func setFirmness(_ side: BedSide, _ value: Int) {
        guard (5...100).contains(value), value.isMultiple(of: 5) else { lastError = "Firmness must be 5–100 in steps of 5"; return }
        send("PSNS", side.rawValue, String(value))
    }
    func preset(_ side: BedSide, _ preset: BedPreset) { send("ACSP", side.rawValue, preset.rawValue, "0") }
    func beginMovementHold(_ side: BedSide, actuator: String, up: Bool) {
        guard ready else { movementStatus = "Bed is not ready"; movementSide = side; return }
        guard heldMovementCommand == nil else { return }
        do {
            let text = try FuzionProtocolCodec.command("ACTS", [side.rawValue, actuator, up ? "100" : "0"])
            heldMovementCommand = text
            heldMovementWasSent = false
            movementAccepted = nil
            movementSide = side
            movementActuator = actuator
            movementStatus = busy ? "Waiting for bed; keep holding" : "Sending move command…"
            append("MOVE", "\(text): queued while button held")
            queue.insert(text, at: 0)
            pump()
        } catch { movementStatus = "Could not prepare movement"; lastError = error.localizedDescription }
    }
    func endMovementHold() {
        guard let heldMovementCommand else { return }
        movementSafetyTask?.cancel(); movementSafetyTask = nil
        self.heldMovementCommand = nil
        queue.removeAll { $0 == heldMovementCommand }
        if heldMovementWasSent {
            movementStatus = "Stop requested; check the bed"
            append("MOVE", "Movement frame sent; sending stop on release")
            stopMovement(preserveMoveResult: true)
        } else {
            movementStatus = "Released before move was sent; bed stayed still"
            append("MOVE", "Movement canceled before transmission")
            if currentCommand == heldMovementCommand {
                commandGeneration += 1
                currentCommand = nil; busy = false; writingFrame = false
                pump()
            }
        }
        heldMovementWasSent = false
    }
    func releaseMovementOrStop() {
        if heldMovementCommand == nil { stopMovement() }
        else { endMovementHold() }
    }
    func stopMovement(preserveMoveResult: Bool = false) {
        movementSafetyTask?.cancel(); movementSafetyTask = nil
        heldMovementCommand = nil
        if !preserveMoveResult { movementAccepted = nil }
        queue.removeAll()
        urgentStopRequested = true
        if !writingFrame { preemptForStop() }
    }
    private func preemptForStop() {
        guard urgentStopRequested else { return }
        urgentStopRequested = false
        hintTimeout?.cancel(); awaitingReply = false; readbackActive = false; readBuffer.removeAll()
        commandGeneration += 1
        busy = false; currentCommand = nil
        do { queue.insert(try FuzionProtocolCodec.command("ACHA", []), at: 0); pump() }
        catch { lastError = error.localizedDescription }
    }
    func light(_ level: Intensity, minutes: Int = 15) { send("UBLS", level.rawValue, String(minutes)) }
    private func parse(_ response: String) {
        append("REPLY", response)
        if verificationPending {
            let verifyValues = response.replacingOccurrences(of: "PASS:ACK", with: "").replacingOccurrences(of: "PASS:", with: "").split(separator: " ")
            guard currentCommand == "SNCG left", response.hasPrefix("PASS:"), verifyValues.count >= 3,
                  Int(verifyValues[1]) != nil, Int(verifyValues[2]) != nil else {
                failSetup("Bed rejected the read-only setup check: \(response)")
                return
            }
            verificationPending = false
            ready = true; connected = true
            lastError = nil
            transition(.ready, "Connected to \(FuzionConstants.localName)")
            append("INFO", "Decoded bed reply to SNCG left; control is ready")
            HealthKitSleepManager.shared.restoreRecoveryIfExpired()
            if let peripheral { UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: savedID); hasSavedBed = true }
            for side in BedSide.allCases {
                send("THPG", side.rawValue); send("CLPG", side.rawValue); send("FWPG", side.rawValue)
                send("SNCG", side.rawValue)
            }
            send("UBLG")
        }
        if let command = currentCommand, command.hasPrefix("ACTS ") {
            movementAccepted = response.hasPrefix("PASS:")
            movementStatus = response.hasPrefix("PASS:") ? "Move request got PASS; release to stop" : "Move request got \(response)"
            append("MOVE", "\(command): \(response)")
        } else if currentCommand?.hasPrefix("ACHA") == true {
            movementStatus = movementAccepted == true ? "Move got PASS before release; stop sent; position unverified" :
                movementAccepted == false ? "Move got FAIL before release; stop sent" :
                "Reply after stop request; move result unknown"
        }
        if response.hasPrefix("FAIL:") {
            let rejected = currentCommand ?? "unknown command"
            append("ERROR", "Bed rejected \(rejected): \(response)")
            // Presence probes are optional; a missing accessory must not look like a lost connection.
            let key = rejected.split(separator: " ").first.map(String.init) ?? ""
            if !["THPG", "CLPG", "FWPG"].contains(key) {
                lastError = "Bed rejected \(rejected): \(response)"
            }
            return
        }
        guard let command = currentCommand, response.hasPrefix("PASS:") else { return }
        let parts = command.split(separator: " ").map(String.init)
        let values = response.replacingOccurrences(of: "PASS:ACK", with: "").replacingOccurrences(of: "PASS:", with: "").split(separator: " ").map(String.init)
        let side = parts.count > 1 ? parts[1] : ""
        if parts.first == "SNCG" { visual.lastPressureCheck = Date() }
        if parts.first == "UBLS", parts.count > 1 { visual.light = Intensity(rawValue: parts[1]) }
        if parts.first == "ACTS", parts.count > 3 {
            if parts[2] == "head" { visual.head = Int(parts[3]) }
            else {
                visual.foot = Int(parts[3])
                visual.left.footPosition = Int(parts[3]); visual.right.footPosition = Int(parts[3])
            }
        }
        if parts.first == "ACSP", parts.count > 2 {
            visual.head = parts[2] == "flat" ? 0 : nil
            visual.foot = parts[2] == "flat" ? 0 : nil
            visual.left.footPosition = visual.foot; visual.right.footPosition = visual.foot
        }
        if ["THMS", "CLMS"].contains(parts.first ?? ""), parts.count > 2 {
            // A set acknowledgement is not a report of either side's actual setting.
            for bedSide in BedSide.allCases {
                let backend = bedSide == .left ? state.left.thermalBackend : state.right.thermalBackend
                send(backend == "frosty" ? "CLMG" : "THMG", bedSide.rawValue)
            }
        }
        if let bedSide = BedSide(rawValue: side), parts.count > 2 {
            var preview = bedSide == .left ? visual.left : visual.right
            if parts.first == "FWTS", let level = Intensity(rawValue: parts[2]) {
                preview.foot = level
                preview.footUntil = nil
                if level != .off, parts.count > 3, let minutes = Double(parts[3]) {
                    preview.footUntil = Date().addingTimeInterval(minutes * 60)
                }
                preview.known = true
                preview.footKnown = true
            }
            if parts.first == "ACTS", parts.count > 3 {
                if parts[2] == "head" { preview.head = Int(parts[3]) }
                if parts[2] == "foot" { preview.footPosition = Int(parts[3]) }
            }
            if parts.first == "ACSP" {
                preview.head = parts[2] == "flat" ? 0 : nil
                preview.footPosition = parts[2] == "flat" ? 0 : nil
            }
            if bedSide == .left { visual.left = preview } else { visual.right = preview }
        }
        if parts.first == "THPG", ["true", "1"].contains(values.first ?? "") {
            if side == "left" { state.left.thermalBackend = "heidi" } else { state.right.thermalBackend = "heidi" }
            send("THMG", side)
        }
        if parts.first == "CLPG", ["true", "1"].contains(values.first ?? "") {
            let backend = side == "left" ? state.left.thermalBackend : state.right.thermalBackend
            if backend == nil {
                if side == "left" { state.left.thermalBackend = "frosty" }
                else { state.right.thermalBackend = "frosty" }
                send("CLMG", side)
            }
        }
        if parts.first == "FWPG", let first = values.first {
            let available = ["true", "1"].contains(first)
            if side == "left" { state.left.footWarmerAvailable = available }
            else { state.right.footWarmerAvailable = available }
            if available { send("FWTG", side) }
        }
        if parts.first == "SNCG", values.count >= 3, let sideValue = BedSide(rawValue: side), let ambient = Int(values[1]), let target = Int(values[2]) {
            if sideValue == .left { state.left.firmness = target; state.left.ambientFirmness = ambient; state.left.firmnessAdjusting = values[0] == "1" }
            else { state.right.firmness = target; state.right.ambientFirmness = ambient; state.right.firmnessAdjusting = values[0] == "1" }
            PressureRebalanceScheduler.shared.observe(side: sideValue, ambient: ambient, reportedTarget: target, adjusting: values[0] == "1")
        }
        if parts.first == "UBLG", let first = values.first, let level = Intensity(rawValue: first) { state.base.light = level }
        if ["THMG", "CLMG"].contains(parts.first ?? ""), let raw = values.first {
            let backend = side == "left" ? state.left.thermalBackend : state.right.thermalBackend
            guard (parts.first == "THMG" && backend == "heidi") ||
                  (parts.first == "CLMG" && backend == "frosty") else { return }
            let mode: ClimateMode = raw.hasPrefix("heating") ? .warm : (raw.hasPrefix("cooling") ? .cool : .off)
            let intensity: Intensity = raw.hasSuffix("low") ? .low : (raw.hasSuffix("med") ? .medium : (raw.hasSuffix("high") ? .high : .off))
            if side == "left" {
                state.left.climate = mode; state.left.intensity = intensity
                visual.left.mode = mode; visual.left.intensity = intensity; visual.left.tempKnown = true
            } else {
                state.right.climate = mode; state.right.intensity = intensity
                visual.right.mode = mode; visual.right.intensity = intensity; visual.right.tempKnown = true
            }
            append("TEMP", "Bed reported \(side) \(mode.rawValue) \(intensity.rawValue) via \(parts[0])")
        }
        if parts.first == "FWTG", let first = values.first, let level = Intensity(rawValue: first) {
            if side == "left" { state.left.footWarmer = level } else { state.right.footWarmer = level }
        }
    }
    private func advanceNotificationSetup(for device: CBPeripheral) {
        guard activeNotificationUUID == nil else { return }
        if !bamkeyNotificationsReady {
            guard let characteristic = notifyCharacteristics[FuzionConstants.bamkey] else { failSetup("BamKey notification characteristic missing", peripheral: device); return }
            activeNotificationUUID = characteristic.uuid
            if characteristic.isNotifying { completeNotification(for: characteristic, error: nil, device: device) }
            else { append("NOTIFY", "Request \(characteristic.uuid)"); device.setNotifyValue(true, for: characteristic) }
            return
        }
        if !notificationQueue.isEmpty {
            let uuid = notificationQueue.removeFirst()
            guard let characteristic = notifyCharacteristics[uuid] else { advanceNotificationSetup(for: device); return }
            activeNotificationUUID = uuid
            if characteristic.isNotifying { completeNotification(for: characteristic, error: nil, device: device) }
            else { append("NOTIFY", "Request \(characteristic.uuid)"); device.setNotifyValue(true, for: characteristic) }
            return
        }
        guard !verificationPending, !ready else { return }
        transportReady = true
        verificationPending = true
        transition(.verifying, "Checking for a bed response…")
        do { queue.append(try FuzionProtocolCodec.command("SNCG", ["left"])); pump() }
        catch { failSetup("Could not prepare read-only bed check: \(error.localizedDescription)", peripheral: device) }
    }
    private func completeNotification(for characteristic: CBCharacteristic, error: Error?, device: CBPeripheral) {
        guard activeNotificationUUID == characteristic.uuid else { return }
        activeNotificationUUID = nil
        if let error {
            let detail = errorDetail("Notify", characteristic.uuid, error)
            append("ERROR", detail)
            if characteristic.uuid == FuzionConstants.bamkey {
                if isSecurityError(error), bamkeySecurityRetries < 1 {
                    bamkeySecurityRetries += 1
                    append("SECURITY", "Retrying BamKey notification after pairing response (1/1)")
                    advanceNotificationSetup(for: device)
                } else { failSetup(detail, peripheral: device) }
                return
            }
        } else if characteristic.isNotifying {
            append("INFO", "Notify enabled: \(characteristic.uuid)")
            if characteristic.uuid == FuzionConstants.bamkey { bamkeyNotificationsReady = true }
        } else if characteristic.uuid == FuzionConstants.bamkey {
            failSetup("BamKey notification did not enable", peripheral: device)
            return
        } else { append("WARN", "Optional notification did not enable: \(characteristic.uuid)") }
        advanceNotificationSetup(for: device)
    }
}

extension BedBluetoothManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if central.state == .poweredOn { reconnectSaved() }
            else { reset("Bluetooth unavailable: \(central.state.rawValue)"); setupPhase = .failed }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        Task { @MainActor in
            guard let devices = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
                  let saved = UserDefaults.standard.string(forKey: savedID),
                  let device = devices.first(where: { $0.identifier.uuidString == saved }) else { return }
            restoredPeripheral = true
            peripheral = device
            device.delegate = self
            transition(.connecting, "Restoring bed connection…")
            if device.state == .connected { transition(.discovering, "Discovering Fuzion service…"); device.discoverServices([FuzionConstants.service]) }
            else if device.state == .disconnected && central.state == .poweredOn { central.connect(device, options: nil) }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        Task { @MainActor in
            let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
            guard advertisedName == FuzionConstants.localName, self.peripheral == nil else { return }
            connect(peripheral)
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            failedConnectAttempts = 0
            transition(.discovering, "Discovering Fuzion service…")
            peripheral.discoverServices([FuzionConstants.service])
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            let detail = error.map { errorDetail("Connect", nil, $0) } ?? "Connection failed"
            append("ERROR", detail)
            reset(detail)
            failedConnectAttempts += 1
            if hasSavedBed && failedConnectAttempts <= 2 {
                transition(.connecting, "Retrying Bluetooth connection (\(failedConnectAttempts)/2)…")
                central.connect(peripheral, options: nil)
            } else { failSetup(detail, peripheral: peripheral) }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            if let error { append("ERROR", errorDetail("Disconnect", nil, error)) }
            if suppressReconnect { suppressReconnect = false; return }
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            reset("Bluetooth disconnected")
            if hasSavedBed {
                transition(.connecting, "Reconnecting…")
                central.connect(peripheral, options: nil)
            } else {
                self.peripheral = nil
                scan()
            }
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            if let error { failSetup(errorDetail("Discover service", FuzionConstants.service, error), peripheral: peripheral); return }
            guard let service = peripheral.services?.first(where: { $0.uuid == FuzionConstants.service }) else { failSetup("Fuzion service missing", peripheral: peripheral); return }
            peripheral.discoverCharacteristics(FuzionConstants.allCharacteristics, for: service)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            if let error { failSetup(errorDetail("Discover characteristics", service.uuid, error), peripheral: peripheral); return }
            guard let chars = service.characteristics else { failSetup("GATT discovery returned no characteristics", peripheral: peripheral); return }
            auth = chars.first { $0.uuid == FuzionConstants.auth }
            bamkey = chars.first { $0.uuid == FuzionConstants.bamkey }
            notifyCharacteristics = Dictionary(uniqueKeysWithValues: chars.filter { FuzionConstants.notifyCharacteristics.contains($0.uuid) }.map { ($0.uuid, $0) })
            guard let auth, let bamkey, auth.properties.contains(.read), bamkey.properties.contains([.read, .notify, .writeWithoutResponse]),
                  let transfer = chars.first(where: { $0.uuid == FuzionConstants.transferInfo }), transfer.properties.contains(.read),
                  notifyCharacteristics[FuzionConstants.bamkey]?.properties.contains(.notify) == true else { failSetup("Required GATT characteristics or properties missing", peripheral: peripheral); return }
            for characteristic in chars { append("GATT", "\(characteristic.uuid): \(characteristic.properties.rawValue)") }
            transition(.securing, "Reading Auth; accept Bluetooth pairing if prompted…")
            append("READ", "\(auth.uuid): Auth session request")
            peripheral.readValue(for: auth)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            completeNotification(for: characteristic, error: error, device: peripheral)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard self.peripheral?.identifier == peripheral.identifier else { return }
            if let error {
                let detail = errorDetail("Read", characteristic.uuid, error)
                append("ERROR", detail)
                if characteristic.uuid == FuzionConstants.auth {
                    if isSecurityError(error), authSecurityRetries < 1 {
                        authSecurityRetries += 1
                        append("SECURITY", "Retrying Auth read after pairing response (1/1)")
                        peripheral.readValue(for: characteristic)
                    } else { failSetup(detail, peripheral: peripheral) }
                } else if characteristic.uuid == FuzionConstants.bamkey {
                    if isSecurityError(error), bamkeyReadSecurityRetries < 1 {
                        bamkeyReadSecurityRetries += 1
                        append("SECURITY", "Retrying BamKey response read after pairing response (1/1)")
                        peripheral.readValue(for: characteristic)
                    } else { failSetup(detail, peripheral: peripheral) }
                } else { lastError = detail }
                return
            }
            guard let value = characteristic.value else { return }
            if characteristic.uuid == FuzionConstants.auth { append("RX", "\(characteristic.uuid): Auth value received (\(value.count) bytes; redacted)") }
            else if characteristic.uuid == FuzionConstants.bamkey && value.count == 16 { append("RX", "\(characteristic.uuid): 16-byte session marker (redacted)") }
            else { append("RX", "\(characteristic.uuid): \(FuzionProtocolCodec.hex(value))") }
            if characteristic.uuid == FuzionConstants.auth {
                guard FuzionProtocolCodec.validSession(value) else { failSetup("Invalid Auth session (\(value.count) bytes)", peripheral: peripheral); return }
                session = value
                authSecurityRetries = 0
                notificationQueue = FuzionConstants.notifyCharacteristics.filter { $0 != FuzionConstants.bamkey && notifyCharacteristics[$0]?.properties.contains(.notify) == true }
                transition(.subscribing, "Enabling BamKey notifications…")
                advanceNotificationSetup(for: peripheral)
            } else if characteristic.uuid == FuzionConstants.bamkey {
                if value.count == 16 && (value == session || value == Data(repeating: 0, count: 16)) {
                    readBuffer.removeAll(); readbackActive = true; append("READ", "\(characteristic.uuid): response")
                    peripheral.readValue(for: characteristic)
                } else if readbackActive {
                    readBuffer.append(value)
                    if let total = FuzionProtocolCodec.readLE(readBuffer, at: 6), total <= 65_536 {
                        if readBuffer.count < total { append("READ", "\(characteristic.uuid): response continuation"); peripheral.readValue(for: characteristic) }
                        else if readBuffer.count == total {
                            do { parse(try FuzionProtocolCodec.decode(readBuffer)) } catch { lastError = error.localizedDescription }
                            finishCommand()
                        } else { lastError = "Oversized Fuzion response"; finishCommand() }
                    }
                }
            }
        }
    }
}
