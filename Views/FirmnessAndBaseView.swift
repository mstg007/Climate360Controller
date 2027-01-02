import SwiftUI

struct FirmnessAndBaseView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @EnvironmentObject var rebalance: PressureRebalanceScheduler
    @State private var side: BedSide = .left
    @State private var firmness = 50.0
    @State private var light: Intensity = .off
    var body: some View {
        NavigationView {
            Form {
                Picker("Side", selection: $side) { ForEach(BedSide.allCases) { Text($0.rawValue.capitalized).tag($0) } }.pickerStyle(.segmented)
                Section("Firmness") {
                    Text("\(Int(firmness))").font(.largeTitle.monospacedDigit())
                    let current = side == .left ? bed.state.left : bed.state.right
                    if let ambient = current.ambientFirmness { Text("Bed reports ambient \(ambient) · target \(current.firmness ?? 0)").font(.caption).foregroundStyle(.secondary) }
                    Slider(value: $firmness, in: 5...100, step: 5)
                    Button("Set Sleep Number") { bed.setFirmness(side, Int(firmness)) }
                    HStack { Button("Sleep") { bed.setFirmness(side, 35) }; Button("Read / TV") { bed.setFirmness(side, 60) }; Button("Firm Refresh") { bed.setFirmness(side, 100) } }
                }
                Section("Overnight pressure re-balance") {
                    Toggle("Enable quiet interval re-balance", isOn: $rebalance.enabled)
                    Toggle("Left side", isOn: $rebalance.leftEnabled).disabled(!rebalance.enabled)
                    Toggle("Right side", isOn: $rebalance.rightEnabled).disabled(!rebalance.enabled)
                    Picker("Interval", selection: $rebalance.intervalHours) { Text("Every hour").tag(1); Text("Every 2 hours").tag(2); Text("Every 3 hours").tag(3); Text("Every 4 hours").tag(4) }
                    Stepper("Left target: \(rebalance.leftTarget == 0 ? "Off" : String(rebalance.leftTarget))", value: $rebalance.leftTarget, in: 0...100, step: 5)
                    Stepper("Right target: \(rebalance.rightTarget == 0 ? "Off" : String(rebalance.rightTarget))", value: $rebalance.rightTarget, in: 0...100, step: 5)
                    Button("Re-Balance Now · \(side.rawValue.capitalized)") { rebalance.rebalanceNow(side) }
                    Text("Runs at quiet intervals from 22:00 to 06:00 while the app is active. Sends PSNS for each configured side.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Base movement · release to stop") {
                    HStack { hold("Head up", actuator: "head", up: true); hold("Head down", actuator: "head", up: false) }
                    HStack { hold("Foot up", actuator: "foot", up: true); hold("Foot down", actuator: "foot", up: false) }
                    Button("STOP ALL") { bed.stopMovement() }.tint(BergerPalette.warm).buttonStyle(.borderedProminent)
                }
                Section("Presets") { ForEach(BedPreset.allCases) { preset in Button(preset.title) { bed.preset(side, preset) } } }
                Section("Under bed light") { Picker("Brightness", selection: $light) { ForEach(Intensity.allCases) { Text($0.rawValue.capitalized).tag($0) } }; Button("Apply light") { bed.light(light) } }
            }.bergerFormStyle().navigationTitle("Bed")
        }
    }
    private func hold(_ title: String, actuator: String, up: Bool) -> some View {
        Text(title).frame(maxWidth: .infinity, minHeight: 58).background(BergerPalette.border, in: RoundedRectangle(cornerRadius: 12))
            .onLongPressGesture(minimumDuration: 0.05, maximumDistance: 40, pressing: { pressing in
                if pressing { bed.beginMovementHold(side, actuator: actuator, up: up) } else { bed.endMovementHold() }
            }, perform: {})
    }
}
