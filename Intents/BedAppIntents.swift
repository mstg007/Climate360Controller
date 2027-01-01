import AppIntents

@available(iOS 16.0, *)
enum IntentSide: String, AppEnum { case left, right
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed side")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.left: "Left", .right: "Right"]
    var bedSide: BedSide { self == .left ? .left : .right }
}
@available(iOS 16.0, *)
enum IntentClimateMode: String, AppEnum { case off, cool, warm
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Temperature mode")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.off: "Off", .cool: "Cool", .warm: "Warm"]
    var mode: ClimateMode { ClimateMode(rawValue: rawValue)! }
}
@available(iOS 16.0, *)
enum IntentIntensity: String, AppEnum { case off, low, medium, high
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intensity")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.off: "Off", .low: "Low", .medium: "Medium", .high: "High"]
    var level: Intensity { Intensity(rawValue: rawValue)! }
}
@available(iOS 16.0, *)
enum IntentPreset: String, AppEnum { case flat, zeroG, snore
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed preset")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.flat: "Flat", .zeroG: "Zero Gravity", .snore: "Snore"]
    var preset: BedPreset { switch self { case .flat: .flat; case .zeroG: .zeroG; case .snore: .snore } }
}
@available(iOS 16.0, *)
struct SetBedTemperatureIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Bed Temperature"
    @Parameter(title: "Side") var side: IntentSide
    @Parameter(title: "Mode") var mode: IntentClimateMode
    @Parameter(title: "Intensity") var intensity: IntentIntensity
    func perform() async throws -> some IntentResult {
        await BedBluetoothManager.shared.setClimate(side.bedSide, mode: mode.mode, intensity: intensity.level)
        return .result()
    }
}
@available(iOS 16.0, *)
struct SetFootWarmerIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Foot Warmer"
    @Parameter(title: "Side") var side: IntentSide
    @Parameter(title: "Intensity") var intensity: IntentIntensity
    func perform() async throws -> some IntentResult {
        await BedBluetoothManager.shared.setFootWarmer(side.bedSide, intensity.level)
        return .result()
    }
}
@available(iOS 16.0, *)
struct SetSleepNumberIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Sleep Number"
    @Parameter(title: "Side") var side: IntentSide
    @Parameter(title: "Number") var target: Int
    func perform() async throws -> some IntentResult {
        await BedBluetoothManager.shared.setFirmness(side.bedSide, target)
        return .result()
    }
}
@available(iOS 16.0, *)
struct SetBedPresetIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Bed Preset"
    @Parameter(title: "Side") var side: IntentSide
    @Parameter(title: "Preset") var preset: IntentPreset
    func perform() async throws -> some IntentResult {
        await BedBluetoothManager.shared.preset(side.bedSide, preset.preset)
        return .result()
    }
}
@available(iOS 16.0, *)
struct ToggleUnderBedLightIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Under Bed Light"
    @Parameter(title: "Level") var level: IntentIntensity
    func perform() async throws -> some IntentResult {
        await BedBluetoothManager.shared.light(level.level)
        return .result()
    }
}
@available(iOS 16.0, *)
struct RebalanceFirmnessIntent: AppIntent {
    static var title: LocalizedStringResource = "Re-Balance Bed Firmness"
    @Parameter(title: "Side") var side: IntentSide
    func perform() async throws -> some IntentResult {
        await PressureRebalanceScheduler.shared.rebalanceNow(side.bedSide)
        return .result()
    }
}
@available(iOS 16.0, *)
struct Climate360Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetBedTemperatureIntent(), phrases: ["Set bed temperature with \(.applicationName)"], shortTitle: "Bed Temperature", systemImageName: "thermometer")
        AppShortcut(intent: SetFootWarmerIntent(), phrases: ["Set foot warmer with \(.applicationName)"], shortTitle: "Foot Warmer", systemImageName: "flame")
        AppShortcut(intent: RebalanceFirmnessIntent(), phrases: ["Rebalance bed with \(.applicationName)"], shortTitle: "Re-Balance", systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: SetBedPresetIntent(), phrases: ["Set bed preset with \(.applicationName)"], shortTitle: "Bed Preset", systemImageName: "bed.double")
        AppShortcut(intent: ToggleUnderBedLightIntent(), phrases: ["Set bed light with \(.applicationName)"], shortTitle: "Bed Light", systemImageName: "lightbulb")
    }
}
