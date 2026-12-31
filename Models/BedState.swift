import Foundation

enum BedSide: String, CaseIterable, Codable, Identifiable { case left, right; var id: String { rawValue } }
enum ClimateMode: String, CaseIterable, Codable, Identifiable { case off, cool, warm; var id: String { rawValue } }
enum Intensity: String, CaseIterable, Codable, Identifiable { case off, low, medium, high; var id: String { rawValue } }
enum BedPreset: String, CaseIterable, Codable, Identifiable {
    case flat, zeroG = "zero_g", snore, watchTV = "watch_tv", read
    var id: String { rawValue }
    var title: String { switch self { case .zeroG: "Zero Gravity"; case .watchTV: "Watch TV"; default: rawValue.capitalized } }
}
struct SideState {
    var climate: ClimateMode = .off
    var intensity: Intensity = .off
    var footWarmer: Intensity = .off
    var firmness: Int? = nil
    var ambientFirmness: Int? = nil
    var firmnessAdjusting = false
    var thermalBackend: String? = nil
    var footWarmerAvailable = false
}
struct BaseState { var light: Intensity = .off; var head: Int? = nil; var foot: Int? = nil }
struct BedState { var left = SideState(); var right = SideState(); var base = BaseState() }
