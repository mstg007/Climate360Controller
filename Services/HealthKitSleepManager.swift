import Foundation
import Combine
import HealthKit

@MainActor final class HealthKitSleepManager: ObservableObject {
    static let shared = HealthKitSleepManager()
    @Published private(set) var summary: MorningSleepSummary?
    @Published private(set) var status = "Health access not requested"
    @Published var asleepSceneEnabled = false { didSet { UserDefaults.standard.set(asleepSceneEnabled, forKey: "health.asleepScene") } }
    @Published var thermalRecoveryEnabled = false { didSet { UserDefaults.standard.set(thermalRecoveryEnabled, forKey: "health.thermalRecovery") } }
    @Published var heartRateAboveBaseline = 12.0 { didSet { UserDefaults.standard.set(heartRateAboveBaseline, forKey: "health.hrThreshold") } }
    @Published var recoverySide: BedSide = .left { didSet { UserDefaults.standard.set(recoverySide.rawValue, forKey: "health.recoverySide") } }
    private let store = HKHealthStore()
    private var observers: [HKObserverQuery] = []
    private var recoveryTask: Task<Void, Never>?
    private let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
    private let hrType = HKObjectType.quantityType(forIdentifier: .heartRate)!
    private let hrvType = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!
    private let respiratoryType = HKObjectType.quantityType(forIdentifier: .respiratoryRate)!
    private var wristType: HKQuantityType? {
        if #available(iOS 16.0, *) { return HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature) }
        return nil
    }
    private var asleepStages: Set<Int> {
        if #available(iOS 16.0, *) {
            return [HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue]
        }
        return [HKCategoryValueSleepAnalysis.asleep.rawValue]
    }
    private init() {
        asleepSceneEnabled = UserDefaults.standard.bool(forKey: "health.asleepScene")
        thermalRecoveryEnabled = UserDefaults.standard.bool(forKey: "health.thermalRecovery")
        if UserDefaults.standard.object(forKey: "health.hrThreshold") != nil { heartRateAboveBaseline = UserDefaults.standard.double(forKey: "health.hrThreshold") }
        recoverySide = BedSide(rawValue: UserDefaults.standard.string(forKey: "health.recoverySide") ?? "left") ?? .left
        if UserDefaults.standard.bool(forKey: "health.requested") { startObservers(); Task { await refresh() } }
    }
    func requestAccess() async {
        guard HKHealthStore.isHealthDataAvailable() else { status = "HealthKit unavailable on this device"; return }
        var types: Set<HKObjectType> = [sleepType, hrType, hrvType, respiratoryType]
        if let wristType { types.insert(wristType) }
        do {
            try await store.requestAuthorization(toShare: [], read: types)
            UserDefaults.standard.set(true, forKey: "health.requested")
            status = "Health access requested"
            startObservers()
            await refresh()
        } catch { status = error.localizedDescription }
    }
    private func startObservers() {
        guard HKHealthStore.isHealthDataAvailable(), observers.isEmpty else { return }
        let observedTypes: [HKSampleType] = [sleepType, hrType]
        for type in observedTypes {
            let observer = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, done, error in
                guard error == nil else { done(); return }
                Task { @MainActor in
                    if let self {
                        if type == self.sleepType {
                            await self.checkAsleepTrigger()
                            done()
                            Task { await self.refresh() }
                            return
                        }
                        if type == self.hrType { await self.checkThermalRecovery() }
                    }
                    done()
                }
            }
            observers.append(observer)
            store.execute(observer)
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { [weak self] ok, error in
                if !ok { Task { @MainActor in self?.status = error?.localizedDescription ?? "Health background delivery unavailable" } }
            }
        }
    }
    private func samples(_ type: HKSampleType, from start: Date, to end: Date, limit: Int = HKObjectQueryNoLimit) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate])
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples ?? []) }
            }
            store.execute(query)
        }
    }
    private func morningWindow(for date: Date) -> (Date, Date) {
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: date)!
        let end = noon
        return (cal.date(byAdding: .hour, value: -18, to: end)!, end)
    }
    private func mergedDuration(_ samples: [HKCategorySample], matching values: Set<Int>, window: (Date, Date)) -> TimeInterval {
        let ranges = samples.filter { values.contains($0.value) }.map { (max($0.startDate, window.0), min($0.endDate, window.1)) }.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
        var total: TimeInterval = 0
        var current: (Date, Date)?
        for range in ranges {
            if let segment = current {
                if range.0 <= segment.1 { current = (segment.0, max(segment.1, range.1)) }
                else { total += segment.1.timeIntervalSince(segment.0); current = range }
            } else { current = range }
        }
        if let segment = current { total += segment.1.timeIntervalSince(segment.0) }
        return total
    }
    private func average(_ samples: [HKQuantitySample], unit: HKUnit, within intervals: [HKCategorySample]) -> Double? {
        let values = samples.filter { item in intervals.contains { $0.startDate <= item.startDate && item.startDate <= $0.endDate } }.map { $0.quantity.doubleValue(for: unit) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
    func refresh() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let window = morningWindow(for: Date())
        do {
            let sleep = try await samples(sleepType, from: window.0, to: window.1).compactMap { $0 as? HKCategorySample }
            let stageValues = asleepStages
            let asleep = sleep.filter { stageValues.contains($0.value) }
            var result = MorningSleepSummary(date: window.1)
            result.inBed = mergedDuration(sleep, matching: [HKCategoryValueSleepAnalysis.inBed.rawValue], window: window)
            result.totalSleep = mergedDuration(sleep, matching: stageValues, window: window)
            if #available(iOS 16.0, *) {
                result.core = mergedDuration(sleep, matching: [HKCategoryValueSleepAnalysis.asleepCore.rawValue], window: window)
                result.deep = mergedDuration(sleep, matching: [HKCategoryValueSleepAnalysis.asleepDeep.rawValue], window: window)
                result.rem = mergedDuration(sleep, matching: [HKCategoryValueSleepAnalysis.asleepREM.rawValue], window: window)
            }
            result.awake = mergedDuration(sleep, matching: [HKCategoryValueSleepAnalysis.awake.rawValue], window: window)
            let heart = try await samples(hrType, from: window.0, to: window.1).compactMap { $0 as? HKQuantitySample }
            let hrv = try await samples(hrvType, from: window.0, to: window.1).compactMap { $0 as? HKQuantitySample }
            let breath = try await samples(respiratoryType, from: window.0, to: window.1).compactMap { $0 as? HKQuantitySample }
            result.averageHeartRate = average(heart, unit: HKUnit.count().unitDivided(by: .minute()), within: asleep)
            var priorHeartRates: [Double] = []
            var bedtimes: [Double] = []
            for day in 1...7 {
                let previous = Calendar.current.date(byAdding: .day, value: -day, to: window.1)!
                let previousWindow = morningWindow(for: previous)
                let priorSleep = try await samples(sleepType, from: previousWindow.0, to: previousWindow.1).compactMap { $0 as? HKCategorySample }.filter { stageValues.contains($0.value) }
                if let first = priorSleep.map(\.startDate).min() {
                    bedtimes.append(first.timeIntervalSince(previousWindow.0) / 60)
                }
                let priorHeart = try await samples(hrType, from: previousWindow.0, to: previousWindow.1).compactMap { $0 as? HKQuantitySample }
                if let value = average(priorHeart, unit: HKUnit.count().unitDivided(by: .minute()), within: priorSleep) { priorHeartRates.append(value) }
            }
            if let first = asleep.map(\.startDate).min() {
                bedtimes.append(first.timeIntervalSince(window.0) / 60)
            }
            if bedtimes.count >= 3 {
                let mean = bedtimes.reduce(0, +) / Double(bedtimes.count)
                result.bedtimeVariabilityMinutes = sqrt(bedtimes.map { pow($0 - mean, 2) }.reduce(0, +) / Double(bedtimes.count))
            }
            if priorHeartRates.count >= 3 { result.baselineHeartRate = priorHeartRates.reduce(0, +) / Double(priorHeartRates.count) }
            result.averageHRV = average(hrv, unit: .secondUnit(with: .milli), within: asleep)
            result.averageRespiratoryRate = average(breath, unit: HKUnit.count().unitDivided(by: .minute()), within: asleep)
            var wrist: [HKQuantitySample] = []
            if let wristType { wrist = try await samples(wristType, from: window.0, to: window.1).compactMap { $0 as? HKQuantitySample } }
            result.wristTemperatureCelsius = wrist.first?.quantity.doubleValue(for: .degreeCelsius())
            var earlier: [HKQuantitySample] = []
            if let wristType { earlier = try await samples(wristType, from: window.0.addingTimeInterval(-14 * 86_400), to: window.0).compactMap { $0 as? HKQuantitySample } }
            let nightly = Array(earlier.prefix(7)).map { $0.quantity.doubleValue(for: .degreeCelsius()) }
            result.baselineNights = nightly.count
            if let current = result.wristTemperatureCelsius, nightly.count >= 5 { result.wristTemperatureDeltaCelsius = current - nightly.reduce(0, +) / Double(nightly.count) }
            summary = result
            restoreRecoveryIfExpired()
            status = sleep.isEmpty ? "No sleep samples for this night" : "Updated \(Date().formatted(date: .omitted, time: .shortened))"
        } catch { status = error.localizedDescription }
    }
    private func checkAsleepTrigger() async {
        guard asleepSceneEnabled, BedBluetoothManager.shared.connected else { return }
        let now = Date()
        guard let recent = try? await samples(sleepType, from: now.addingTimeInterval(-3 * 3600), to: now, limit: 20).compactMap({ $0 as? HKCategorySample }) else { return }
        let asleep = asleepStages
        guard let sample = recent.first(where: { asleep.contains($0.value) && now.timeIntervalSince($0.startDate) < 20 * 60 && now.timeIntervalSince($0.endDate) < 20 * 60 }) else { return }
        let key = "health.lastAsleepNight"
        let night = String(Int(morningWindow(for: sample.startDate).1.timeIntervalSince1970))
        guard UserDefaults.standard.string(forKey: key) != night else { return }
        UserDefaults.standard.set(night, forKey: key)
        let bed = BedBluetoothManager.shared
        bed.light(.off)
        for side in BedSide.allCases {
            bed.setFootWarmer(side, .off)
            bed.setClimate(side, mode: .cool, intensity: .medium)
            bed.send("SNCG", side.rawValue)
            bed.send("LRAG", side.rawValue)
        }
    }
    private func checkThermalRecovery() async {
        guard thermalRecoveryEnabled, BedBluetoothManager.shared.connected else { return }
        let now = Date()
        guard let recent = try? await samples(hrType, from: now.addingTimeInterval(-10 * 60), to: now, limit: 20).compactMap({ $0 as? HKQuantitySample }),
              !recent.isEmpty, let newest = recent.first, now.timeIntervalSince(newest.endDate) < 10 * 60 else { return }
        let sleep = (try? await samples(sleepType, from: now.addingTimeInterval(-2 * 3600), to: now, limit: 20).compactMap { $0 as? HKCategorySample }) ?? []
        let asleep = asleepStages
        guard sleep.contains(where: { asleep.contains($0.value) && now.timeIntervalSince($0.endDate) < 20 * 60 }) else { return }
        let current = recent.map { $0.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) }.reduce(0, +) / Double(recent.count)
        guard let baseline = summary?.baselineHeartRate, current > baseline + heartRateAboveBaseline else { return }
        let key = "health.lastRecovery"
        guard now.timeIntervalSince1970 - UserDefaults.standard.double(forKey: key) > 90 * 60 else { return }
        let bed = BedBluetoothManager.shared
        let sideState = recoverySide == .left ? bed.state.left : bed.state.right
        guard sideState.climate == .cool else { return }
        let next: Intensity = sideState.intensity == .low ? .medium : .high
        guard next != sideState.intensity else { return }
        UserDefaults.standard.set(sideState.intensity.rawValue, forKey: "health.recoveryPreviousLevel")
        UserDefaults.standard.set(recoverySide.rawValue, forKey: "health.recoveryPreviousSide")
        UserDefaults.standard.set(now.addingTimeInterval(90 * 60).timeIntervalSince1970, forKey: "health.recoveryExpiry")
        bed.setClimate(recoverySide, mode: .cool, intensity: next, minutes: 120)
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: key)
        recoveryTask?.cancel()
        recoveryTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90 * 60 * 1_000_000_000)
            if !Task.isCancelled { restoreRecoveryIfExpired() }
        }
    }
    func restoreRecoveryIfExpired() {
        let defaults = UserDefaults.standard
        let expiry = defaults.double(forKey: "health.recoveryExpiry")
        guard expiry > 0, Date().timeIntervalSince1970 >= expiry, BedBluetoothManager.shared.connected,
              let level = Intensity(rawValue: defaults.string(forKey: "health.recoveryPreviousLevel") ?? ""),
              let side = BedSide(rawValue: defaults.string(forKey: "health.recoveryPreviousSide") ?? "") else { return }
        BedBluetoothManager.shared.setClimate(side, mode: .cool, intensity: level)
        defaults.removeObject(forKey: "health.recoveryExpiry")
    }
}
