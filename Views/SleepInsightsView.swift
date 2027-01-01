import SwiftUI

struct SleepInsightsView: View {
    @EnvironmentObject var health: HealthKitSleepManager
    private func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return "\(minutes / 60)h \(minutes % 60)m"
    }
    private func summaryLine(_ title: String, value: String) -> some View { HStack { Text(title); Spacer(); Text(value).bold() } }
    var body: some View {
        NavigationView {
            Form {
                if let summary = health.summary {
                    Section("Sleep overview") { SleepSummaryVisual(summary: summary) }
                }
                Section("Morning sleep summary") {
                    if let summary = health.summary {
                        summaryLine("Total sleep", value: duration(summary.totalSleep))
                        summaryLine("In bed", value: duration(summary.inBed))
                        summaryLine("Deep", value: duration(summary.deep))
                        summaryLine("REM", value: duration(summary.rem))
                        summaryLine("Core", value: duration(summary.core))
                        summaryLine("Average heart rate", value: summary.averageHeartRate.map { String(format: "%.0f bpm", $0) } ?? "—")
                        summaryLine("Average HRV", value: summary.averageHRV.map { String(format: "%.0f ms", $0) } ?? "—")
                        summaryLine("Breathing rate", value: summary.averageRespiratoryRate.map { String(format: "%.1f/min", $0) } ?? "—")
                        summaryLine("Wrist temperature delta", value: summary.wristTemperatureDeltaCelsius.map { String(format: "%+.2f °C", $0) } ?? "—")
                        if summary.baselineNights < 5 { Text("Wrist temperature delta needs five earlier nights of samples.").font(.caption).foregroundStyle(.secondary) }
                    } else { Text("No summary yet") }
                    Text(health.status).font(.caption).foregroundStyle(.secondary)
                    Button("Allow Health access") { Task { await health.requestAccess() } }
                    Button("Refresh summary") { Task { await health.refresh() } }
                }
                Section("Sleep automation") {
                    Toggle("Run Asleep scene", isOn: $health.asleepSceneEnabled)
                    Text("On a recent sleep-stage update: lights off, foot warmers off, core cool medium, and read firmness/Responsive Air status.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Thermal recovery from heart rate", isOn: $health.thermalRecoveryEnabled)
                    Picker("Recovery side", selection: $health.recoverySide) { ForEach(BedSide.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                    HStack { Text("BPM above baseline"); Spacer(); TextField("BPM", value: $health.heartRateAboveBaseline, format: .number).keyboardType(.decimalPad).frame(width: 65) }
                    Text("Watch wrist temperature is saved once per night, so it cannot drive a real-time overnight rule. HealthKit updates may arrive late.").font(.caption).foregroundStyle(.secondary)
                }
            }.bergerFormStyle().navigationTitle("Sleep Insights")
        }
    }
}
