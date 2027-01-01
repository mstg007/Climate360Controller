import SwiftUI

@main struct Climate360ControllerApp: App {
    @StateObject private var bed = BedBluetoothManager.shared
    @StateObject private var scheduler = SmartTempScheduler.shared
    @StateObject private var health = HealthKitSleepManager.shared
    @StateObject private var rebalance = PressureRebalanceScheduler.shared
    private let watchReceiver = WatchCommandReceiver.shared
    var body: some Scene {
        WindowGroup { MainTabView().environmentObject(bed).environmentObject(scheduler).environmentObject(health).environmentObject(rebalance).tint(BergerPalette.amber).background(BergerPalette.black).preferredColorScheme(.dark) }
    }
}
