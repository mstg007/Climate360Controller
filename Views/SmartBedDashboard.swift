import SwiftUI

struct SmartBedDashboard: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @EnvironmentObject var scheduler: SmartTempScheduler
    @State private var light: Intensity = .off
    private var lightHeat: Double { Double([Intensity.off, .low, .medium, .high].firstIndex(of: bed.visual.light ?? .off) ?? 0) / 3 }
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 18) {
                    sharedControls
                    if geometry.size.width >= 768 {
                        HStack(alignment: .top, spacing: 18) {
                            SideControlsView(side: .left).frame(maxWidth: .infinity)
                            SideControlsView(side: .right).frame(maxWidth: .infinity)
                        }
                    } else {
                        SideControlsView(side: .left)
                        SideControlsView(side: .right)
                    }
                }.padding()
            }.background(BergerPalette.black)
        }
    }
    private var sharedControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Shared Bed Controls").font(.title.bold()).foregroundStyle(BergerPalette.amber)
            Text(bed.connected ? "Connected to Smart bed 00CB2E" : "Reconnecting…")
                .font(.headline).foregroundStyle(bed.connected ? BergerPalette.amber : BergerPalette.warm)
            Text("Under-Bed Lighting").font(.title2.bold())
            MattressPreview(light: lightHeat)
            HStack {
                ForEach(Intensity.allCases) { level in
                    Button(level == .medium ? "Med" : level.rawValue.capitalized) {
                        light = level; bed.light(level)
                    }.frame(maxWidth: .infinity, minHeight: 56).buttonStyle(.bordered)
                }
            }
            Text("Shared Foot Elevation").font(.title2.bold())
            Text("Moves the foot of both sides together. Hold to move, release to stop; 3-second safety stop.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                MovementHoldButton(bed: bed, side: .right, actuator: "foot", up: true, title: "Foot Up")
                MovementHoldButton(bed: bed, side: .right, actuator: "foot", up: false, title: "Foot Down")
            }
            if bed.movementActuator == "foot" { Text(bed.movementStatus).font(.caption.bold()).foregroundStyle(BergerPalette.amber) }
            Text("Shared Base Presets").font(.title2.bold())
            HStack {
                Button("Flat") { bed.preset(.right, .flat) }
                Button("Zero G") { bed.preset(.right, .zeroG) }
                Button("Snore") { bed.preset(.right, .snore) }
            }.buttonStyle(.bordered)
            Button("Emergency Stop All Movement") { bed.stopMovement() }
                .buttonStyle(.bordered).tint(BergerPalette.warm)
            HStack {
                Button {
                    bed.stopMovement()
                    for side in BedSide.allCases {
                        bed.setClimate(side, mode: .off, intensity: .off)
                        bed.setFootWarmer(side, .off)
                    }
                    bed.preset(.right, .flat)
                    bed.light(.off)
                } label: {
                    Label("All Flat & Off", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 56)
                }.buttonStyle(.borderedProminent).tint(BergerPalette.warm)
                Button {
                    scheduler.startBedtime()
                } label: {
                    Label("Start Overnight Routine", systemImage: "moon.stars").frame(maxWidth: .infinity, minHeight: 56)
                }.buttonStyle(.borderedProminent).tint(BergerPalette.amber)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(BergerPalette.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(BergerPalette.border))
    }
}

private struct SideControlsView: View {
    let side: BedSide
    @EnvironmentObject var bed: BedBluetoothManager
    @EnvironmentObject var rebalance: PressureRebalanceScheduler
    @AppStorage("dashboard.leftTarget") private var leftTarget = 50
    @AppStorage("dashboard.rightTarget") private var rightTarget = 50
    @State private var favorite1 = 35
    @State private var favorite2 = 60
    @State private var climateMinutes = 120
    @State private var footMinutes = 120
    private var target: Int { side == .left ? leftTarget : rightTarget }
    private var visual: SideVisualState { side == .left ? bed.visual.left : bed.visual.right }
    private var reported: Int? { side == .left ? bed.state.left.firmness : bed.state.right.firmness }
    private var rebalanceBinding: Binding<Bool> {
        Binding(get: { side == .left ? rebalance.leftEnabled : rebalance.rightEnabled },
                set: { value in
                    if side == .left { rebalance.leftEnabled = value } else { rebalance.rightEnabled = value }
                    rebalance.enabled = rebalance.leftEnabled || rebalance.rightEnabled
                })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(side == .left ? "RIC • Left Side" : "ANNA • Right Side")
                .font(.title.bold()).foregroundStyle(BergerPalette.amber)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .padding(.horizontal)
                .background(BergerPalette.card, in: RoundedRectangle(cornerRadius: 16))
            firmnessCard
            temperatureCard
            footCard
            positionCard
            pressureCard
        }.onAppear {
            favorite1 = UserDefaults.standard.object(forKey: "favorite1.\(side.rawValue)") as? Int ?? 35
            favorite2 = UserDefaults.standard.object(forKey: "favorite2.\(side.rawValue)") as? Int ?? 60
        }
    }
    private var firmnessCard: some View {
        card("Sleep Number Firmness", "circle.dotted") {
            ZStack {
                Circle().stroke(BergerPalette.border, lineWidth: 8)
                Circle().trim(from: 0, to: Double(target) / 100)
                    .stroke(BergerPalette.amber, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90)).shadow(color: BergerPalette.amber.opacity(0.6), radius: 9)
                Text("\(target)").font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(BergerPalette.amber)
            }.frame(width: 152, height: 152).frame(maxWidth: .infinity)
            Text(reported.map { "Bed-reported target: \($0)" } ?? "Last sent target: \(target)")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                action("−5 Softer", "minus") { setTarget(target - 5) }
                action("+5 Firmer", "plus") { setTarget(target + 5) }
            }
            HStack {
                action("Favorite 1", "star") { setTarget(favorite1) }
                action("Favorite 2", "star") { setTarget(favorite2) }
            }
            HStack {
                Button("Save 1") { favorite1 = target; UserDefaults.standard.set(target, forKey: "favorite1.\(side.rawValue)") }
                Button("Save 2") { favorite2 = target; UserDefaults.standard.set(target, forKey: "favorite2.\(side.rawValue)") }
            }.font(.caption).buttonStyle(.bordered)
        }
    }
    private var temperatureCard: some View {
        card("Core Temperature", "thermometer") {
            Text(visual.tempKnown ? "\(visual.mode.rawValue.capitalized) · \(visual.intensity.rawValue.capitalized)" : "No confirmed setting")
                .font(.title2.bold())
            LevelBar(level: visual.mode == .cool ? visual.intensity : .off, color: BergerPalette.cool)
            LevelBar(level: visual.mode == .warm ? visual.intensity : .off, color: BergerPalette.warm)
            HStack {
                action("Cool", "snowflake", BergerPalette.cool) { bed.setClimate(side, mode: .cool, intensity: .low, minutes: climateMinutes) }
                action("Warm", "flame", BergerPalette.warm) { bed.setClimate(side, mode: .warm, intensity: .low, minutes: climateMinutes) }
                action("Off", "power") { bed.setClimate(side, mode: .off, intensity: .off) }
            }
            HStack {
                ForEach([Intensity.low, .medium, .high]) { level in
                    Button(level == .medium ? "Med" : level.rawValue.capitalized) {
                        guard visual.mode != .off else { bed.lastError = "Choose Cool or Warm first."; return }
                        bed.setClimate(side, mode: visual.mode, intensity: level, minutes: climateMinutes)
                    }.frame(maxWidth: .infinity, minHeight: 56).buttonStyle(.bordered)
                }
            }
            timerRow([60,120,240,480], value: $climateMinutes)
        }
    }
    private var footCard: some View {
        card("Foot Warming", "shoeprints.fill") {
            MattressPreview(heat: Double(index(visual.foot)) / 3)
            LevelBar(level: visual.foot, color: BergerPalette.warm)
            Text(visual.footKnown ? "Last confirmed: \(visual.foot.rawValue.capitalized)" : "No confirmed setting")
            if let until = visual.footUntil {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(until > context.date ? "\(Int(ceil(until.timeIntervalSince(context.date) / 60))) min remaining (estimate)" : "Timer elapsed")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                ForEach(Intensity.allCases) { level in
                    Button(level == .medium ? "Med" : level.rawValue.capitalized) {
                        bed.setFootWarmer(side, level, minutes: footMinutes)
                    }.frame(maxWidth: .infinity, minHeight: 56).buttonStyle(.bordered)
                }
            }
            timerRow([60,120,240,360], value: $footMinutes)
        }
    }
    private var positionCard: some View {
        card("Side Position & Elevation", "bed.double") {
            BasePreview(head: visual.head, foot: visual.footPosition)
            Text(visual.head == nil ? "Live head position not available" : "Last commanded head position")
                .font(.caption).foregroundStyle(.secondary)
            if bed.movementSide == side, bed.movementActuator == "head", !bed.movementStatus.isEmpty { Text(bed.movementStatus).font(.caption.bold()).foregroundStyle(BergerPalette.amber) }
            HStack {
                MovementHoldButton(bed: bed, side: side, actuator: "head", up: true, title: "Head Up")
                MovementHoldButton(bed: bed, side: side, actuator: "head", up: false, title: "Head Down")
            }
        }
    }
    private var pressureCard: some View {
        card("Responsive Air", "waveform.path") {
            Text(rebalance.enabled && rebalanceBinding.wrappedValue ? "Active" : "Off")
                .font(.title2.bold()).foregroundStyle(BergerPalette.amber)
            if let checked = bed.visual.lastPressureCheck {
                Text("Last checked \(checked.formatted(date: .omitted, time: .shortened))").font(.caption)
            }
            Toggle("Overnight re-balance", isOn: rebalanceBinding)
            action("Re-Balance Now", "arrow.triangle.2.circlepath") { rebalance.rebalanceNow(side) }
        }
    }
    private func setTarget(_ value: Int) {
        let next = min(100, max(5, value))
        if side == .left { leftTarget = next; rebalance.leftTarget = next }
        else { rightTarget = next; rebalance.rightTarget = next }
        bed.setFirmness(side, next)
    }
    private func index(_ value: Intensity) -> Int { [Intensity.off,.low,.medium,.high].firstIndex(of: value) ?? 0 }
    private func card<Content: View>(_ title: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.title2.bold()).foregroundStyle(BergerPalette.amber)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(BergerPalette.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(BergerPalette.border))
    }
    private func action(_ label: String, _ icon: String, _ color: Color = BergerPalette.amber, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(label, systemImage: icon).font(.headline).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 56)
        }.buttonStyle(.bordered).tint(color)
    }
    private func timerRow(_ options: [Int], value: Binding<Int>) -> some View {
        HStack {
            ForEach(options, id: \.self) { minutes in
                Button("\(minutes / 60)h") { value.wrappedValue = minutes }
                    .frame(maxWidth: .infinity, minHeight: 44).buttonStyle(.bordered)
                    .tint(value.wrappedValue == minutes ? BergerPalette.amber : .gray)
            }
        }.accessibilityLabel("Timer duration")
    }
}
