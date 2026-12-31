import AppIntents

enum WatchBedSide: String, AppEnum {
    case left, right
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed side")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.left: "Left", .right: "Right"]
}
enum WatchBedAction: String, AppEnum {
    case cool, warm, footWarm, footOff, rebalance, snore, light, lightOff
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed control")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .cool: "Cool", .warm: "Warm", .footWarm: "Foot Warm", .footOff: "Foot Off",
        .rebalance: "Re-Balance Firmness", .snore: "Snore Elevation", .light: "Light On", .lightOff: "Light Off"
    ]
}
struct WatchBedControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Control Climate360 Bed"
    @Parameter(title: "Side") var side: WatchBedSide
    @Parameter(title: "Control") var control: WatchBedAction
    func perform() async throws -> some IntentResult {
        try await WatchBridge.shared.send(control.rawValue, side: side.rawValue)
        return .result()
    }
}
struct WatchBedShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WatchBedControlIntent(), phrases: ["Control my bed with \(.applicationName)"], shortTitle: "Bed Control", systemImageName: "bed.double")
    }
}
