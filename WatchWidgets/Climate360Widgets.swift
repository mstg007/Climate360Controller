import SwiftUI
import WidgetKit
import AppIntents

enum WidgetBedSide: String, AppEnum {
    case left, right
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed side")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.left: "Left", .right: "Right"]
}
enum WidgetBedAction: String, AppEnum {
    case cool, warm, footWarm, footOff, rebalance, snore, light, lightOff
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bed action")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .cool: "Cool", .warm: "Warm", .footWarm: "Foot Warm", .footOff: "Foot Off",
        .rebalance: "Re-Balance", .snore: "Snore", .light: "Light On", .lightOff: "Light Off"
    ]
}
struct WidgetBedIntent: AppIntent {
    static var title: LocalizedStringResource = "Control Bed"
    @Parameter(title: "Side") var side: WidgetBedSide
    @Parameter(title: "Action") var action: WidgetBedAction
    init() {}
    init(_ side: WidgetBedSide, _ action: WidgetBedAction) { self.side = side; self.action = action }
    func perform() async throws -> some IntentResult {
        try await WatchBridge.shared.send(action.rawValue, side: side.rawValue)
        return .result()
    }
}
struct BedWidgetEntry: TimelineEntry { let date: Date }
struct BedWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BedWidgetEntry { BedWidgetEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (BedWidgetEntry) -> Void) { completion(BedWidgetEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BedWidgetEntry>) -> Void) {
        completion(Timeline(entries: [BedWidgetEntry(date: .now)], policy: .never))
    }
}
struct BedWidgetView: View {
    var body: some View {
        VStack(spacing: 2) {
            HStack { Text("Left").font(.caption2); control(.left, .cool, "snowflake"); control(.left, .warm, "flame"); control(.left, .rebalance, "arrow.triangle.2.circlepath") }
            HStack { Text("Right").font(.caption2); control(.right, .cool, "snowflake"); control(.right, .warm, "flame"); control(.right, .rebalance, "arrow.triangle.2.circlepath") }
            HStack { control(.left, .footWarm, "shoeprints.fill"); control(.right, .footWarm, "shoeprints.fill"); control(.left, .snore, "bed.double"); control(.right, .snore, "bed.double"); control(.left, .light, "lightbulb"); control(.left, .lightOff, "lightbulb.slash") }
        }.containerBackground(BergerPalette.black, for: .widget)
    }
    private func control(_ side: WidgetBedSide, _ action: WidgetBedAction, _ symbol: String) -> some View {
        Button(intent: WidgetBedIntent(side, action)) { Image(systemName: symbol).font(.caption2) }.buttonStyle(.plain)
            .tint(action == .cool ? BergerPalette.cool : action == .warm || action == .footWarm ? BergerPalette.warm : BergerPalette.amber)
            .accessibilityLabel("\(side.rawValue) \(action.rawValue)")
    }
}
@main struct Climate360BedWidget: Widget {
    let kind = "Climate360BedControls"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BedWidgetProvider()) { _ in BedWidgetView() }
            .configurationDisplayName("Climate360 Controls")
            .description("Quick climate, firmness and bed controls.")
            .supportedFamilies([.accessoryRectangular])
    }
}
