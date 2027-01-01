import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    var body: some View {
        TabView {
            ClimateControlView().tabItem { Label("Climate", systemImage: "thermometer") }
            SleepInsightsView().tabItem { Label("Sleep", systemImage: "moon.stars") }
            FirmnessAndBaseView().tabItem { Label("Bed", systemImage: "bed.double") }
            ScheduleBuilderView().tabItem { Label("Schedule", systemImage: "clock") }
            NightstandClockView().tabItem { Label("Nightstand", systemImage: "moon") }
            BLEDebugConsoleView().tabItem { Label("Debug", systemImage: "waveform.path") }
        }
        .toolbarBackground(BergerPalette.black, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .tint(BergerPalette.amber)
        .safeAreaInset(edge: .top) {
            HStack {
                Text("Berger Climate360").font(.headline)
                Spacer()
                Circle().fill(bed.connected ? BergerPalette.amber : BergerPalette.warm).frame(width: 8, height: 8)
                Text(bed.connected ? "Connected" : (bed.hasSavedBed ? "Reconnecting..." : bed.status)).font(.caption)
                if !bed.hasSavedBed && !bed.connected { Button("Scan") { bed.scan() }.font(.caption) }
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(BergerPalette.card, in: Capsule())
            .padding(.horizontal)
        }
        .alert("Bed message", isPresented: Binding(get: { bed.lastError != nil }, set: { if !$0 { bed.lastError = nil } })) { Button("OK") { bed.lastError = nil } } message: { Text(bed.lastError ?? "") }
    }
}
