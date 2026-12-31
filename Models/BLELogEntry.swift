import Foundation

struct BLELogEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let direction: String
    let detail: String
}
