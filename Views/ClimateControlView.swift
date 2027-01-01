import SwiftUI

struct ClimateControlView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @State private var side: BedSide = .left
    @State private var mode: ClimateMode = .off
    @State private var intensity: Intensity = .low
    @State private var foot: Intensity = .off
    @State private var minutes = 120
    var body: some View {
        NavigationStack {
            Form {
                Picker("Side", selection: $side) { ForEach(BedSide.allCases) { Text($0.rawValue.capitalized).tag($0) } }.pickerStyle(.segmented)
                Section("Core temperature") {
                    Picker("Mode", selection: $mode) { ForEach(ClimateMode.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                        .tint(mode == .cool ? BergerPalette.cool : mode == .warm ? BergerPalette.warm : BergerPalette.amber)
                    Picker("Intensity", selection: $intensity) { ForEach([Intensity.low, .medium, .high]) { Text($0.rawValue.capitalized).tag($0) } }
                    Picker("Auto shutoff", selection: $minutes) { Text("1 hr").tag(60); Text("2 hrs").tag(120); Text("4 hrs").tag(240); Text("8 hrs").tag(480); Text("10 hrs").tag(600) }
                    Button("Apply temperature") { bed.setClimate(side, mode: mode, intensity: intensity, minutes: minutes) }.buttonStyle(.borderedProminent)
                        .tint(mode == .cool ? BergerPalette.cool : mode == .warm ? BergerPalette.warm : BergerPalette.amber)
                }
                Section("Foot warmer") {
                    Picker("Level", selection: $foot) { ForEach(Intensity.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                    Button("Apply foot warmer") { bed.setFootWarmer(side, foot, minutes: min(minutes, 360)) }.tint(BergerPalette.warm)
                }
                Text("Available modes depend on your bed's installed thermal modules. The debug console shows device replies.").font(.caption).foregroundStyle(.secondary)
            }.bergerFormStyle().navigationTitle("Climate")
        }
    }
}
