import SwiftUI

@main struct Climate360ControllerApp: App {
    @StateObject private var bed = BedBluetoothManager.shared
    @StateObject private var scheduler = SmartTempScheduler.shared
    @StateObject private var health = HealthKitSleepManager.shared
    @StateObject private var rebalance = PressureRebalanceScheduler.shared
    private let watchReceiver = WatchCommandReceiver.shared
    @StateObject private var bridge = LocalBedBridge.shared
    var body: some Scene {
        WindowGroup { MainTabView().environmentObject(bed).environmentObject(scheduler).environmentObject(health).environmentObject(rebalance).environmentObject(bridge).tint(BergerPalette.amber).background(BergerPalette.black).preferredColorScheme(.dark).onAppear { bridge.start() } }
    }
}
