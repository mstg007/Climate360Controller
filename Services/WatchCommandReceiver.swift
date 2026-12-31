import Foundation
import WatchConnectivity

@MainActor final class WatchCommandReceiver: NSObject, WCSessionDelegate {
    static let shared = WatchCommandReceiver()
    private override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            guard BedBluetoothManager.shared.connected else { replyHandler(["error": "Bed is reconnecting on iPhone"]); return }
            guard let action = message["action"] as? String,
                  let sideText = message["side"] as? String,
                  let side = BedSide(rawValue: sideText) else { replyHandler(["error": "Invalid watch command"]); return }
            let bed = BedBluetoothManager.shared
            switch action {
            case "cool": bed.setClimate(side, mode: .cool, intensity: .medium)
            case "warm": bed.setClimate(side, mode: .warm, intensity: .medium)
            case "footWarm": bed.setFootWarmer(side, .medium)
            case "footOff": bed.setFootWarmer(side, .off)
            case "rebalance": PressureRebalanceScheduler.shared.rebalanceNow(side)
            case "snore": bed.preset(side, .snore)
            case "light": bed.light(.low)
            case "lightOff": bed.light(.off)
            default: replyHandler(["error": "Unknown watch command"]); return
            }
            replyHandler(["queued": true])
        }
    }
}
