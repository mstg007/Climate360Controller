import Foundation
import Combine

@MainActor final class PressureRebalanceScheduler: ObservableObject {
    static let shared = PressureRebalanceScheduler()
    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "rebalance.enabled") } }
    @Published var leftTarget: Int { didSet { UserDefaults.standard.set(leftTarget, forKey: "rebalance.left") } }
    @Published var rightTarget: Int { didSet { UserDefaults.standard.set(rightTarget, forKey: "rebalance.right") } }
    @Published var intervalHours: Int { didSet { UserDefaults.standard.set(intervalHours, forKey: "rebalance.interval") } }
    @Published var leftEnabled: Bool { didSet { UserDefaults.standard.set(leftEnabled, forKey: "rebalance.leftEnabled") } }
    @Published var rightEnabled: Bool { didSet { UserDefaults.standard.set(rightEnabled, forKey: "rebalance.rightEnabled") } }
    private let cooldown: TimeInterval = 30 * 60
    private var timer: Timer?
    private var lastFirmnessPoll = Date.distantPast
    private let firedKey = "rebalance.lastSlot"
    private init() {
        let defaults = UserDefaults.standard
        enabled = defaults.bool(forKey: "rebalance.enabled")
        leftTarget = defaults.object(forKey: "rebalance.left") as? Int ?? 0
        rightTarget = defaults.object(forKey: "rebalance.right") as? Int ?? 0
        intervalHours = defaults.object(forKey: "rebalance.interval") as? Int ?? 2
        leftEnabled = defaults.object(forKey: "rebalance.leftEnabled") as? Bool ?? defaults.bool(forKey: "rebalance.enabled")
        rightEnabled = defaults.object(forKey: "rebalance.rightEnabled") as? Bool ?? defaults.bool(forKey: "rebalance.enabled")
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
    }
    func rebalanceNow(_ side: BedSide) {
        let target = side == .left ? leftTarget : rightTarget
        guard target >= 5, target <= 100, target.isMultiple(of: 5) else {
            BedBluetoothManager.shared.lastError = "Choose a target Sleep Number for \(side.rawValue) first"
            return
        }
        BedBluetoothManager.shared.setFirmness(side, target)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "rebalance.lastAdjustment.\(side.rawValue)")
    }
    private func isEnabled(_ side: BedSide) -> Bool { enabled && (side == .left ? leftEnabled : rightEnabled) }
    private func canAdjust(_ side: BedSide) -> Bool {
        let last = UserDefaults.standard.double(forKey: "rebalance.lastAdjustment.\(side.rawValue)")
        return Date().timeIntervalSince1970 - last >= cooldown
    }
    func observe(side: BedSide, ambient: Int, reportedTarget: Int, adjusting: Bool) {
        let configured = side == .left ? leftTarget : rightTarget
        guard configured > 0 else { return }
        let drift = abs(ambient - configured)
        if drift >= 5 && !adjusting {
            BedBluetoothManager.shared.append("DRIFT", "\(side.rawValue): ambient \(ambient), bed target \(reportedTarget), configured \(configured)")
            let hour = Calendar.current.component(.hour, from: Date())
            if isEnabled(side), (hour >= 22 || hour < 6), canAdjust(side), BedBluetoothManager.shared.connected { rebalanceNow(side) }
        }
    }
    private func tick() {
        guard enabled, BedBluetoothManager.shared.connected else { return }
        let now = Date(), calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)
        guard hour >= 22 || hour < 6 else { return }
        if now.timeIntervalSince(lastFirmnessPoll) >= 15 * 60 {
            lastFirmnessPoll = now
            for side in BedSide.allCases { BedBluetoothManager.shared.send("SNCG", side.rawValue) }
        }
        let interval = max(1, min(4, intervalHours))
        let overnightHour = (hour + 2) % 24
        guard overnightHour.isMultiple(of: interval), minute == 0 else { return }
        let slot = "\(calendar.startOfDay(for: now).timeIntervalSince1970)-\(hour)"
        guard UserDefaults.standard.string(forKey: firedKey) != slot else { return }
        UserDefaults.standard.set(slot, forKey: firedKey)
        for side in BedSide.allCases where isEnabled(side) && canAdjust(side) {
            if (side == .left ? leftTarget : rightTarget) > 0 { rebalanceNow(side) }
        }
    }
}
