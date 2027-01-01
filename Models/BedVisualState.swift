import Foundation

// Acknowledged command targets. The bed does not report all positions or timers.
struct SideVisualState {
    var mode: ClimateMode = .off
    var intensity: Intensity = .off
    var foot: Intensity = .off
    var footUntil: Date?
    var known = false
    var footKnown = false
    var tempKnown = false
    var head: Int?
    var footPosition: Int?
}

struct BedVisualState {
    var left = SideVisualState()
    var right = SideVisualState()
    var head: Int?
    var foot: Int?
    var light: Intensity?
    var lastPressureCheck: Date?
}
