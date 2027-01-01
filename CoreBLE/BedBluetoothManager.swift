import CoreBluetooth
import Foundation
import Combine

@MainActor final class BedBluetoothManager: NSObject, ObservableObject {
    static let shared = BedBluetoothManager()
    @Published var connected = false
    @Published private(set) var hasSavedBed = UserDefaults.standard.string(forKey: "climate360.peripheralID") != nil
    @Published var status = "Starting Bluetooth…"
    @Published var state = BedState()
    @Published var visual = BedVisualState()
    @Published var log: [BLELogEntry] = []
    @Published var simulation = false
    @Published var lastError: String?
    var writeDelay: TimeInterval = 0.1
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var bamkey: CBCharacteristic?
    private var auth: CBCharacteristic?
    private var notifyCharacteristics: [CBUUID: CBCharacteristic] = [:]
    private var pendingNotifications = Set<CBUUID>()
    private var bamkeyNotificationsReady = false
    private var session: Data?
    private var ready = false
    private var queue: [String] = []
    private var busy = false
    private var writingFrame = false
    private var urgentStopRequested = false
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
    func scan() {
        guard !simulation, central.state == .poweredOn else { return }
        status = "Scanning for \(FuzionConstants.localName)…"
        central.scanForPeripherals(withServices: [FuzionConstants.service], options: nil)
    }
    private func reconnectSaved() {
        guard let raw = UserDefaults.standard.string(forKey: savedID), let id = UUID(uuidString: raw) else { scan(); return }
        if restoredPeripheral {
            if let peripheral, peripheral.state == .disconnected { central.connect(peripheral, options: nil) }
            return
        }
        status = "Reconnecting..."
        if let found = central.retrievePeripherals(withIdentifiers: [id]).first { connect(found) }
        else { status = "Saved bed unavailable. Forget it to pair again." }
    }
    private func connect(_ device: CBPeripheral) {
        central.stopScan()
        peripheral = device
        device.delegate = self
        status = hasSavedBed ? "Reconnecting..." : "Connecting…"
        if device.state == .connected { device.discoverServices([FuzionConstants.service]) }
        else if device.state != .connecting { central.connect(device, options: nil) }
    }
    func forgetBed() {
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        UserDefaults.standard.removeObject(forKey: savedID)
        hasSavedBed = false
        restoredPeripheral = false
        peripheral = nil
        reset("Ready to pair")
        scan()
    }
    private func reset(_ message: String) {
        connected = false; ready = false; bamkey = nil; auth = nil; session = nil
        notifyCharacteristics.removeAll(); pendingNotifications.removeAll(); bamkeyNotificationsReady = false
        readbackActive = false
        queue.removeAll(); busy = false; writingFrame = false; urgentStopRequested = false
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
        busy = true
        writingFrame = true
        commandGeneration += 1
        let generation = commandGeneration
        let text = queue.removeFirst()
        currentCommand = text
        if simulation {
            append("SIM TX", text)
            currentCommand = nil; busy = false; writingFrame = false; pump(); return
        }
        guard ready, let peripheral, let bamkey else { currentCommand = nil; busy = false; writingFrame = false; lastError = "Connection lost"; return }
        let frame = FuzionProtocolCodec.frame(text)
        let chunkSize = max(1, peripheral.maximumWriteValueLength(for: .withoutResponse))
        Task { @MainActor in
            for start in stride(from: 0, to: frame.count, by: chunkSize) {
                guard ready, generation == commandGeneration else { currentCommand = nil; busy = false; writingFrame = false; return }
                let chunk = frame.subdata(in: start..<min(start + chunkSize, frame.count))
                append("TX", "\(bamkey.uuid): \(FuzionProtocolCodec.hex(chunk))  [\(text)]")
                peripheral.writeValue(chunk, for: bamkey, type: .withoutResponse)
                if start + chunkSize < frame.count { try? await Task.sleep(nanoseconds: 50_000_000) }
            }
            writingFrame = false
            if urgentStopRequested { preemptForStop(); return }
            awaitingReply = true
            hintTimeout?.cancel()
            hintTimeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled && awaitingReply && generation == commandGeneration { lastError = "No bed response for \(text)"; finishCommand() }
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
    func move(_ side: BedSide, actuator: String, up: Bool) { send("ACTS", side.rawValue, actuator, up ? "100" : "0") }
    func stopMovement() {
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
        if response.hasPrefix("FAIL:") { lastError = response; return }
        guard let command = currentCommand, response.hasPrefix("PASS:") else { return }
        let parts = command.split(separator: " ").map(String.init)
        let values = response.replacingOccurrences(of: "PASS:ACK", with: "").replacingOccurrences(of: "PASS:", with: "").split(separator: " ").map(String.init)
        let side = parts.count > 1 ? parts[1] : ""
        if parts.first == "SNCG" { visual.lastPressureCheck = Date() }
        if parts.first == "UBLS", parts.count > 1 { visual.light = Intensity(rawValue: parts[1]) }
        if parts.first == "ACTS", parts.count > 3 {
            if parts[2] == "head" { visual.head = Int(parts[3]) } else { visual.foot = Int(parts[3]) }
        }
        if parts.first == "ACSP", parts.count > 2 {
            visual.head = parts[2] == "flat" ? 0 : nil
            visual.foot = parts[2] == "flat" ? 0 : nil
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
            if ["THMS", "CLMS"].contains(parts[0]) {
                let raw = parts[2]
                preview.mode = raw == "off" ? .off : raw.hasPrefix("heating") ? .warm : .cool
                preview.intensity = raw.hasSuffix("med") ? .medium : raw.hasSuffix("high") ? .high : raw.hasSuffix("low") ? .low : .off
                preview.known = true
                preview.tempKnown = true
            }
            if bedSide == .left { visual.left = preview } else { visual.right = preview }
        }
        if parts.first == "THPG", values.first == "true" { if side == "left" { state.left.thermalBackend = "heidi" } else { state.right.thermalBackend = "heidi" } }
        if parts.first == "CLPG", values.first == "true" {
            if side == "left" && state.left.thermalBackend == nil { state.left.thermalBackend = "frosty" }
            if side == "right" && state.right.thermalBackend == nil { state.right.thermalBackend = "frosty" }
        }
        if parts.first == "FWPG", let first = values.first { if side == "left" { state.left.footWarmerAvailable = first != "0" } else { state.right.footWarmerAvailable = first != "0" } }
        if parts.first == "SNCG", values.count >= 3, let sideValue = BedSide(rawValue: side), let ambient = Int(values[1]), let target = Int(values[2]) {
            if sideValue == .left { state.left.firmness = target; state.left.ambientFirmness = ambient; state.left.firmnessAdjusting = values[0] == "1" }
            else { state.right.firmness = target; state.right.ambientFirmness = ambient; state.right.firmnessAdjusting = values[0] == "1" }
            PressureRebalanceScheduler.shared.observe(side: sideValue, ambient: ambient, reportedTarget: target, adjusting: values[0] == "1")
        }
        if parts.first == "UBLG", let first = values.first, let level = Intensity(rawValue: first) { state.base.light = level }
        if ["THMG", "CLMG"].contains(parts.first ?? ""), let raw = values.first {
            let mode: ClimateMode = raw.hasPrefix("heating") ? .warm : (raw.hasPrefix("cooling") ? .cool : .off)
            let intensity: Intensity = raw.hasSuffix("low") ? .low : (raw.hasSuffix("med") ? .medium : (raw.hasSuffix("high") ? .high : .off))
            if side == "left" { state.left.climate = mode; state.left.intensity = intensity }
            else { state.right.climate = mode; state.right.intensity = intensity }
        }
        if parts.first == "FWTG", let first = values.first, let level = Intensity(rawValue: first) {
            if side == "left" { state.left.footWarmer = level } else { state.right.footWarmer = level }
        }
    }
    private func finishNotificationSetup(for peripheral: CBPeripheral) {
        guard pendingNotifications.isEmpty, !ready else { return }
        guard bamkeyNotificationsReady else { reset("BamKey notification channel unavailable"); return }
        ready = true; connected = true; status = "Connected"; append("INFO", "Authenticated Fuzion connection")
        HealthKitSleepManager.shared.restoreRecoveryIfExpired()
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: savedID)
        hasSavedBed = true
        for side in BedSide.allCases { send("THPG", side.rawValue); send("CLPG", side.rawValue); send("FWPG", side.rawValue); send("SNCG", side.rawValue); send("THMG", side.rawValue); send("CLMG", side.rawValue); send("FWTG", side.rawValue) }
        send("UBLG")
    }
}

extension BedBluetoothManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if central.state == .poweredOn { reconnectSaved() }
            else { reset("Bluetooth unavailable: \(central.state.rawValue)") }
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
            status = "Reconnecting..."
            if device.state == .connected { device.discoverServices([FuzionConstants.service]) }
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
            status = "Discovering Fuzion service…"
            peripheral.discoverServices([FuzionConstants.service])
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            reset(error?.localizedDescription ?? "Connection failed")
            if hasSavedBed { status = "Reconnecting..."; central.connect(peripheral, options: nil) }
            else { self.peripheral = nil; scan() }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard UserDefaults.standard.string(forKey: savedID) == peripheral.identifier.uuidString else { return }
            reset("Reconnecting...")
            central.connect(peripheral, options: nil)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == FuzionConstants.service }) else { reset("Fuzion service missing"); return }
            peripheral.discoverCharacteristics(FuzionConstants.allCharacteristics, for: service)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil, let chars = service.characteristics else { reset("GATT discovery failed"); return }
            auth = chars.first { $0.uuid == FuzionConstants.auth }
            bamkey = chars.first { $0.uuid == FuzionConstants.bamkey }
            notifyCharacteristics = Dictionary(uniqueKeysWithValues: chars.filter { FuzionConstants.notifyCharacteristics.contains($0.uuid) }.map { ($0.uuid, $0) })
            guard let auth, let bamkey, auth.properties.contains(.read), bamkey.properties.contains([.read, .notify, .writeWithoutResponse]),
                  let transfer = chars.first(where: { $0.uuid == FuzionConstants.transferInfo }), transfer.properties.contains(.read),
                  FuzionConstants.notifyCharacteristics.allSatisfy({ notifyCharacteristics[$0]?.properties.contains(.notify) == true }) else { reset("Required GATT characteristics or properties missing"); return }
            for characteristic in chars { append("GATT", "\(characteristic.uuid): \(characteristic.properties.rawValue)") }
            status = "Authenticating; accept Bluetooth pairing if prompted…"
            append("READ", "\(auth.uuid): Auth session request")
            peripheral.readValue(for: auth)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard pendingNotifications.contains(characteristic.uuid) else { return }
            pendingNotifications.remove(characteristic.uuid)
            if let error { append("ERROR", "Notify \(characteristic.uuid): \(error.localizedDescription)") }
            else if characteristic.isNotifying { append("INFO", "Notify enabled: \(characteristic.uuid)") }
            if characteristic.uuid == FuzionConstants.bamkey { bamkeyNotificationsReady = error == nil && characteristic.isNotifying }
            finishNotificationSetup(for: peripheral)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            if let error { lastError = error.localizedDescription; if characteristic.uuid == FuzionConstants.auth { reset("Authentication failed") }; return }
            guard let value = characteristic.value else { return }
            append("RX", "\(characteristic.uuid): \(FuzionProtocolCodec.hex(value))")
            if characteristic.uuid == FuzionConstants.auth {
                guard FuzionProtocolCodec.validSession(value) else { reset("Invalid Auth session"); return }
                session = value
                pendingNotifications = Set(FuzionConstants.notifyCharacteristics)
                for uuid in FuzionConstants.notifyCharacteristics {
                    guard let characteristic = notifyCharacteristics[uuid] else { continue }
                    if characteristic.isNotifying {
                        pendingNotifications.remove(uuid)
                        if uuid == FuzionConstants.bamkey { bamkeyNotificationsReady = true }
                    } else { peripheral.setNotifyValue(true, for: characteristic) }
                }
                finishNotificationSetup(for: peripheral)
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
