import Foundation
import Combine

@MainActor final class SmartTempScheduler: ObservableObject {
    static let shared = SmartTempScheduler()
    @Published var schedules: [ClimateSchedule] = [] { didSet { save() } }
    private var timer: Timer?
    private var fired = Set<String>()
    private let storageKey = "climate360.schedules"
    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey), let saved = try? JSONDecoder().decode([ClimateSchedule].self, from: data) { schedules = saved }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
    }
    private func save() { if let data = try? JSONEncoder().encode(schedules) { UserDefaults.standard.set(data, forKey: storageKey) } }
    func startBedtime() {
        guard let index = schedules.firstIndex(where: { !$0.stages.isEmpty }) else {
            BedBluetoothManager.shared.lastError = "Add a bedtime routine first."
            return
        }
        schedules[index].enabled = true
        let stages = schedules[index].stages
        guard let firstTime = stages.map({ ($0.hour * 60 + $0.minute + 360) % 1440 }).min() else { return }
        for stage in stages where (stage.hour * 60 + stage.minute + 360) % 1440 == firstTime {
            BedBluetoothManager.shared.setClimate(stage.side, mode: stage.mode, intensity: stage.intensity)
            BedBluetoothManager.shared.setFootWarmer(stage.side, stage.footWarmer)
        }
    }
    private func tick() {
        let now = Date(); let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now), minute = calendar.component(.minute, from: now)
        let day = calendar.startOfDay(for: now).timeIntervalSince1970
        for schedule in schedules where schedule.enabled {
            for stage in schedule.stages where stage.hour == hour && stage.minute == minute {
                let token = "\(day)-\(schedule.id)-\(stage.id)"
                guard fired.insert(token).inserted else { continue }
                BedBluetoothManager.shared.setClimate(stage.side, mode: stage.mode, intensity: stage.intensity)
                BedBluetoothManager.shared.setFootWarmer(stage.side, stage.footWarmer)
            }
        }
        if fired.count > 200 { fired.removeAll() }
    }
}
