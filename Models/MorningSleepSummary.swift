import Foundation

struct MorningSleepSummary {
    var date: Date
    var inBed: TimeInterval = 0
    var totalSleep: TimeInterval = 0
    var core: TimeInterval = 0
    var deep: TimeInterval = 0
    var rem: TimeInterval = 0
    var awake: TimeInterval = 0
    var bedtimeVariabilityMinutes: Double?
    var averageHeartRate: Double?
    var baselineHeartRate: Double?
    var averageHRV: Double?
    var averageRespiratoryRate: Double?
    var wristTemperatureCelsius: Double?
    var wristTemperatureDeltaCelsius: Double?
    var baselineNights = 0
}
