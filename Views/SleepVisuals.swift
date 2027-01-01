import SwiftUI

struct SleepSummaryVisual: View {
    var summary: MorningSleepSummary
    private var hours: Double { summary.totalSleep / 3600 }
    private var stages: [(String, TimeInterval, Color)] {
        [("Deep", summary.deep, Color(red: 0.45, green: 0.35, blue: 0.85)),
         ("Core", summary.core, BergerPalette.cool),
         ("REM", summary.rem, BergerPalette.amber),
         ("Awake", summary.awake, BergerPalette.warm)]
    }
    private var total: TimeInterval { max(1, stages.reduce(0) { $0 + $1.1 }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                Circle().stroke(BergerPalette.border, lineWidth: 9)
                Circle().trim(from: 0, to: min(1, hours / 8))
                    .stroke(BergerPalette.amber, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack {
                    Text(String(format: "%.1f h", hours)).font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("Total sleep").font(.caption)
                }
            }.frame(width: 150, height: 150).frame(maxWidth: .infinity)
            Text(summary.totalSleep == 0 ? "No sleep recorded" : hours >= 8 ? "8-hour reference reached" : "Below 8-hour reference")
                .font(.caption.bold()).foregroundStyle(BergerPalette.amber)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(stages.indices, id: \.self) { index in
                        let stage = stages[index]
                        if stage.1 > 0 {
                            RoundedRectangle(cornerRadius: 4).fill(stage.2)
                                .frame(width: max(0, (geo.size.width - 6) * stage.1 / total))
                        }
                    }
                }
            }.frame(height: 14)
            ForEach(stages.indices, id: \.self) { index in
                let stage = stages[index]
                HStack {
                    Circle().fill(stage.2).frame(width: 10, height: 10)
                    Text(stage.0); Spacer()
                    Text("\(Int(stage.1 / 60)) min").foregroundStyle(.secondary)
                }
            }
            metric("Overnight heart rate", summary.averageHeartRate.map { String(format: "%.0f bpm", $0) }, icon: "heart")
            metric("Breathing rate", summary.averageRespiratoryRate.map { String(format: "%.1f / min", $0) }, icon: "lungs")
            metric("Bedtime variability", summary.bedtimeVariabilityMinutes.map { String(format: "±%.0f min", $0) }, icon: "clock")
        }
    }
    private func metric(_ name: String, _ value: String?, icon: String) -> some View {
        HStack { Label(name, systemImage: icon); Spacer(); Text(value ?? "—").bold() }
    }
}

struct RoutineTimeline: View {
    var stages: [ClimateStage]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Bedtime", systemImage: "moon")
                Spacer()
                Label("Asleep", systemImage: "snowflake")
                Spacer()
                Label("Wake Up", systemImage: "sun.max")
            }.font(.caption.bold()).foregroundStyle(BergerPalette.amber)
            Capsule().fill(LinearGradient(colors: [BergerPalette.warm, BergerPalette.cool, BergerPalette.amber], startPoint: .leading, endPoint: .trailing)).frame(height: 5)
            if stages.isEmpty { Text("Add a stage to see the schedule.").foregroundStyle(.secondary) }
            ForEach(stages.sorted { ($0.hour * 60 + $0.minute + 720) % 1440 < ($1.hour * 60 + $1.minute + 720) % 1440 }) { stage in
                HStack {
                    Image(systemName: stage.footWarmer != .off ? "shoeprints.fill" : stage.mode == .cool ? "snowflake" : "sun.max")
                    Text(String(format: "%02d:%02d", stage.hour, stage.minute)).monospacedDigit()
                    Text("\(stage.side.rawValue.capitalized) · \(stage.mode.rawValue.capitalized)")
                }.foregroundStyle(stage.mode == .cool ? BergerPalette.cool : BergerPalette.warm)
            }
            Text("Asleep scene is triggered separately by recent HealthKit sleep updates.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
