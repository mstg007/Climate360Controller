import SwiftUI
import UIKit

struct SetupDiagnosticsView: View {
    @EnvironmentObject var bridge: LocalBedBridge
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("iPad Wi-Fi bridge").font(.title2.bold())
                    Text(bridge.status).foregroundStyle(BergerPalette.amber)
                    Text("Keep this iPad plugged in with Berger Climate360 open. Other devices on the same home Wi-Fi can open this address in Safari.")
                    Text(bridge.url).font(.body.monospaced()).textSelection(.enabled)
                    Button("Copy address") { UIPasteboard.general.string = bridge.url }
                        .buttonStyle(.borderedProminent).disabled(!bridge.url.hasPrefix("http"))
                    Button("Refresh Wi-Fi address") { bridge.refreshURL() }.buttonStyle(.bordered)
                    Text("The address includes a private access key. Share it only with people who should control the bed.")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    BLEDebugConsoleView()
                }.padding()
            }
            .background(BergerPalette.black)
            .navigationTitle("Setup & Diagnostics")
        }
    }
}
