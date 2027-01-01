import SwiftUI

struct SmartBedDashboard: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @EnvironmentObject var rebalance: PressureRebalanceScheduler
    @AppStorage("dashboard.side") private var storedSide = "left"
    @AppStorage("dashboard.leftTarget") private var leftTarget = 50
    @AppStorage("dashboard.rightTarget") private var rightTarget = 50
    @AppStorage("dashboard.favoriteHead") private var favoriteHead = -1
    @AppStorage("dashboard.favoriteFoot") private var favoriteFoot = -1
    private var side: BedSide { BedSide(rawValue: storedSide) ?? .left }
    private var target: Int { side == .left ? leftTarget : rightTarget }
    private var visual: SideVisualState { side == .left ? bed.visual.left : bed.visual.right }
    private var heat: Double { Double(index(visual.foot)) / 3 }
    private var light: Double { Double(index(bed.visual.light ?? .off)) / 3 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    sideButton(.left, "Left Side")
                    sideButton(.right, "Right Side")
                }
                firmnessPanel
                basePanel
                footPanel
                temperaturePanel
                lightingPanel
                pressurePanel
            }.padding()
        }
        .background(BergerPalette.black)
    }
    private var firmnessPanel: some View {
                panel("Sleep Number", icon: "circle.dotted") {
                    ZStack {
                        Circle().stroke(BergerPalette.border, lineWidth: 7)
                        Circle().trim(from: 0, to: Double(target) / 100)
                            .stroke(BergerPalette.amber, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90)).shadow(color: BergerPalette.amber.opacity(0.5), radius: 8)
                        VStack {
                            Text("\(target)").font(.system(size: 48, weight: .bold, design: .rounded)).foregroundStyle(BergerPalette.amber)
                            Text("Target").font(.caption)
                        }
                    }.frame(width: 150, height: 150).frame(maxWidth: .infinity)
                    HStack {
                        action("−5 Softer", "minus") { setTarget(target - 5) }
                        action("+5 Firmer", "plus") { setTarget(target + 5) }
                    }
                    if let reported = (side == .left ? bed.state.left : bed.state.right).firmness {
                        Text("Bed target: \(reported)").foregroundStyle(.secondary)
                    }
                }
    }

    private var basePanel: some View {
                panel("Adjustable Base", icon: "bed.double") {
                    BasePreview(head: bed.visual.head, foot: bed.visual.foot)
                    Text(bed.visual.head == nil || bed.visual.foot == nil ? "Position not fully reported" : "Last commanded position")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        action("Favorite", "star") {
                            if favoriteHead >= 0 && favoriteFoot >= 0 {
                                bed.send("ACTS", side.rawValue, "head", String(favoriteHead))
                                bed.send("ACTS", side.rawValue, "foot", String(favoriteFoot))
                            } else { bed.lastError = "Save a known position first." }
                        }
                        action("Save", "square.and.arrow.down") {
                            guard let head = bed.visual.head, let foot = bed.visual.foot else { bed.lastError = "Position is not known."; return }
                            favoriteHead = head; favoriteFoot = foot
                        }
                    }
                    HStack {
                        action("Flat", "bed.double") { bed.preset(side, .flat) }
                        action("Zero G", "figure.seated") { bed.preset(side, .zeroG) }
                        action("Snore", "moon") { bed.preset(side, .snore) }
                    }
                    HStack { hold("Head Up", "head", true); hold("Head Down", "head", false) }
                    HStack { hold("Foot Up", "foot", true); hold("Foot Down", "foot", false) }
                    action("Stop movement", "stop.fill") { bed.stopMovement() }
                }
    }

    private var footPanel: some View {
                panel("Foot Warming", icon: "shoeprints.fill") {
                    MattressPreview(heat: heat)
                    LevelBar(level: visual.foot, color: BergerPalette.warm)
                    Text(visual.known ? "Last command: \(visual.foot.rawValue.capitalized)" : "Setting unavailable")
                    if let until = visual.footUntil {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(until > context.date ? "\(Int(ceil(until.timeIntervalSince(context.date) / 60))) min remaining (estimate)" : "Timer elapsed")
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        action("Cooler", "minus") { setFoot(index(visual.foot) - 1) }
                        action("Warmer", "plus") { setFoot(index(visual.foot) + 1) }
                    }
                    levels { level in bed.setFootWarmer(side, level) }
                }
    }

    private var temperaturePanel: some View {
                panel("Temperature", icon: "thermometer") {
                    Text(visual.known ? "\(visual.mode.rawValue.capitalized) · \(visual.intensity.rawValue.capitalized)" : "Setting unavailable")
                        .font(.system(size: 28, weight: .bold))
                    LevelBar(level: visual.mode == .cool ? visual.intensity : .off, color: BergerPalette.cool)
                    LevelBar(level: visual.mode == .warm ? visual.intensity : .off, color: BergerPalette.warm)
                    HStack {
                        action("Cool", "snowflake", color: BergerPalette.cool) { bed.setClimate(side, mode: .cool, intensity: .low) }
                        action("Warm", "flame", color: BergerPalette.warm) { bed.setClimate(side, mode: .warm, intensity: .low) }
                        action("Off", "power") { bed.setClimate(side, mode: .off, intensity: .off) }
                    }
                    HStack {
                        action("Less", "minus") { climateStep(-1) }
                        action("More", "plus") { climateStep(1) }
                    }
                }
    }

    private var lightingPanel: some View {
                panel("Under-Bed Lighting", icon: "lightbulb") {
                    MattressPreview(light: light)
                    Text(bed.visual.light.map { "Last command: \($0.rawValue.capitalized)" } ?? "Setting unavailable")
                    levels { bed.light($0) }
                }
    }

    private var pressurePanel: some View {
                panel("Responsive Air", icon: "waveform.path") {
                    Text(rebalance.enabled ? "Local automation active" : "Off")
                        .foregroundStyle(BergerPalette.amber)
                    if let checked = bed.visual.lastPressureCheck {
                        Text("Last checked \(checked.formatted(date: .omitted, time: .shortened))").font(.caption)
                    } else { Text("No pressure check yet").font(.caption) }
                    Toggle("Overnight re-balance", isOn: $rebalance.enabled)
                    Toggle("Left side", isOn: $rebalance.leftEnabled).disabled(!rebalance.enabled)
                    Toggle("Right side", isOn: $rebalance.rightEnabled).disabled(!rebalance.enabled)
                    action("Re-Balance Now", "arrow.triangle.2.circlepath") { rebalance.rebalanceNow(side) }
                }
    }

    private func index(_ level: Intensity) -> Int { [Intensity.off, .low, .medium, .high].firstIndex(of: level) ?? 0 }
    private func setTarget(_ value: Int) {
        let next = min(100, max(5, value))
        if side == .left { leftTarget = next; rebalance.leftTarget = next }
        else { rightTarget = next; rebalance.rightTarget = next }
        bed.setFirmness(side, next)
    }
    private func setFoot(_ value: Int) {
        let all: [Intensity] = [.off, .low, .medium, .high]
        bed.setFootWarmer(side, all[min(3, max(0, value))])
    }
    private func climateStep(_ delta: Int) {
        guard visual.mode != .off else { bed.lastError = "Choose Cool or Warm first."; return }
        let all: [Intensity] = [.off, .low, .medium, .high]
        bed.setClimate(side, mode: visual.mode, intensity: all[min(3, max(1, index(visual.intensity) + delta))])
    }
    private func panel<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.title2.bold()).foregroundStyle(BergerPalette.amber)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(BergerPalette.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(BergerPalette.border, lineWidth: 1))
    }
    private func action(_ title: String, _ icon: String, color: Color = BergerPalette.amber, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon).font(.headline).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 54)
        }.buttonStyle(.bordered).tint(color)
    }
    private func sideButton(_ value: BedSide, _ title: String) -> some View {
        action(title, "person.crop.circle") { storedSide = value.rawValue }
            .tint(side == value ? BergerPalette.amber : .gray)
            .accessibilityAddTraits(side == value ? .isSelected : [])
    }
    private func levels(_ apply: @escaping (Intensity) -> Void) -> some View {
        HStack {
            ForEach(Intensity.allCases) { level in
                Button(level == .medium ? "Med" : level.rawValue.capitalized) { apply(level) }
                    .frame(maxWidth: .infinity, minHeight: 48).buttonStyle(.bordered)
            }
        }
    }
    private func hold(_ title: String, _ actuator: String, _ up: Bool) -> some View {
        Label(title, systemImage: up ? "arrow.up" : "arrow.down")
            .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            .background(BergerPalette.border, in: RoundedRectangle(cornerRadius: 12))
            .onLongPressGesture(minimumDuration: 0.05, maximumDistance: 40, pressing: { pressing in
                if pressing { bed.move(side, actuator: actuator, up: up) } else { bed.stopMovement() }
            }, perform: {})
            .accessibilityLabel("\(title), hold to move")
    }
}
