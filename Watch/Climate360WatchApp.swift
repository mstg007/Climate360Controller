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
                control("Cool", "cool", BergerPalette.cool)
                control("Warm", "warm", BergerPalette.warm)
                control("Foot Warm", "footWarm", BergerPalette.warm)
                control("Foot Off", "footOff", BergerPalette.amber)
                control("Re-Balance", "rebalance", BergerPalette.amber)
                control("Snore Elevation", "snore", BergerPalette.amber)
                control("Light", "light", BergerPalette.amber)
                control("Light Off", "lightOff", BergerPalette.amber)
                Text(bridge.status).font(.footnote).foregroundStyle(.secondary)
            }
        }.background(BergerPalette.black).tint(BergerPalette.amber)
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
