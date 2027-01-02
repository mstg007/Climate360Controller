import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @State private var setup = false
    var body: some View {
        TabView {
            SmartBedDashboard().tabItem { Label("Smart Bed", systemImage: "bed.double") }
            SleepInsightsView().tabItem { Label("Sleep", systemImage: "moon.stars") }
            ScheduleBuilderView().tabItem { Label("Routines", systemImage: "clock") }
            NightstandClockView().tabItem { Label("Nightstand", systemImage: "moon") }
        }
        .tint(BergerPalette.amber)
        .safeAreaInset(edge: .top) {
            HStack {
                Text("Berger Climate360").font(.headline)
                Spacer()
                Circle().fill(bed.connected ? BergerPalette.amber : BergerPalette.warm).frame(width: 8, height: 8)
                Text(bed.connected ? "Connected" : bed.status).font(.caption)
                if bed.setupPhase == .failed { Button("Retry") { bed.retryConnection() }.font(.caption) }
                else if !bed.hasSavedBed && !bed.connected { Button("Scan") { bed.scan() }.font(.caption) }
                Button { setup = true } label: { Label("Setup", systemImage: "gearshape") }.font(.caption)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(BergerPalette.card, in: Capsule())
            .padding(.horizontal)
        }
        .sheet(isPresented: $setup) { SetupDiagnosticsView() }
        .alert("Bed message", isPresented: Binding(get: { bed.lastError != nil }, set: { if !$0 { bed.lastError = nil } })) { Button("OK") { bed.lastError = nil } } message: { Text(bed.lastError ?? "") }
    }
}
