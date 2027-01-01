import SwiftUI

struct ScheduleBuilderView: View {
    @EnvironmentObject var scheduler: SmartTempScheduler
    var body: some View {
        NavigationStack {
            List {
                ForEach($scheduler.schedules) { $schedule in
                    Section {
                        RoutineTimeline(stages: schedule.stages)
                        TextField("Routine name", text: $schedule.name)
                        Toggle("Enabled", isOn: $schedule.enabled)
                        ForEach($schedule.stages) { $stage in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack { Picker("Hour", selection: $stage.hour) { ForEach(0..<24) { Text(String(format: "%02d", $0)).tag($0) } }; Picker("Minute", selection: $stage.minute) { ForEach(0..<60) { Text(String(format: "%02d", $0)).tag($0) } } }
                                Picker("Side", selection: $stage.side) { ForEach(BedSide.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                                Picker("Mode", selection: $stage.mode) { ForEach(ClimateMode.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                                Picker("Core intensity", selection: $stage.intensity) { ForEach(Intensity.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                                Picker("Foot warmer", selection: $stage.footWarmer) { ForEach(Intensity.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                            }
                        }.onDelete { schedule.stages.remove(atOffsets: $0) }
                        Button("Add stage") { schedule.stages.append(ClimateStage()) }
                    } header: { Text(schedule.name) }
                }.onDelete { scheduler.schedules.remove(atOffsets: $0) }
                Button("Add routine") { scheduler.schedules.append(ClimateSchedule()) }
                Text("Schedules run while the app is active. Keep Nightstand open overnight; iOS may suspend work after the app goes to the background.").font(.caption).foregroundStyle(.secondary)
            }.bergerFormStyle().navigationTitle("SmartTemp")
        }
    }
}
