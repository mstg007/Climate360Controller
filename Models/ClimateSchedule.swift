import Foundation

struct ClimateStage: Identifiable, Codable {
    var id = UUID()
    var hour = 21
    var minute = 30
    var side: BedSide = .left
    var mode: ClimateMode = .off
    var intensity: Intensity = .off
    var footWarmer: Intensity = .off
}
struct ClimateSchedule: Identifiable, Codable {
    var id = UUID()
    var name = "Overnight"
    var enabled = false
    var stages: [ClimateStage] = [ClimateStage()]
}
