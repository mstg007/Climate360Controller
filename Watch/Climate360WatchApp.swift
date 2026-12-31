import SwiftUI

@main struct Climate360WatchApp: App {
    @StateObject private var bridge = WatchBridge.shared
    var body: some Scene { WindowGroup { WatchRemoteView().environmentObject(bridge) } }
}

struct WatchRemoteView: View {
    @EnvironmentObject var bridge: WatchBridge
    @State private var side = "left"
    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                Picker("Side", selection: $side) { Text("Left").tag("left"); Text("Right").tag("right") }
                control("Cool", "cool", .blue)
                control("Warm", "warm", .orange)
                control("Foot Warm", "footWarm", .orange)
                control("Foot Off", "footOff", .gray)
                control("Re-Balance", "rebalance", .green)
                control("Snore Elevation", "snore", .purple)
                control("Light", "light", .yellow)
                control("Light Off", "lightOff", .gray)
                Text(bridge.status).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private func control(_ label: String, _ action: String, _ tint: Color) -> some View {
        Button(label) {
            Task {
                do { try await bridge.send(action, side: side); bridge.status = "Sent \(label)" }
                catch { bridge.status = error.localizedDescription }
            }
        }.tint(tint)
    }
}
