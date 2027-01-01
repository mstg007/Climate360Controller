import Foundation
import Combine
import WatchConnectivity

enum WatchBedError: LocalizedError {
    case unavailable, rejected(String)
    var errorDescription: String? {
        switch self { case .unavailable: "iPhone is unreachable"; case .rejected(let message): message }
    }
}

@MainActor final class WatchBridge: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchBridge()
    @Published var status = "Connecting to iPhone…"
    private override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
        else { status = "Watch Connectivity unavailable" }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.status = state == .activated ? "Ready" : (error?.localizedDescription ?? "iPhone unavailable") }
    }
    func send(_ action: String, side: String) async throws {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { throw WatchBedError.unavailable }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.sendMessage(["action": action, "side": side], replyHandler: { response in
                if let message = response["error"] as? String { continuation.resume(throwing: WatchBedError.rejected(message)) }
                else if response["queued"] as? Bool == true { continuation.resume() }
                else { continuation.resume(throwing: WatchBedError.rejected("No iPhone acknowledgment")) }
            }, errorHandler: { error in continuation.resume(throwing: error) })
        }
    }
}
