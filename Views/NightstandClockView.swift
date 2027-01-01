import SwiftUI

struct NightstandClockView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @State private var lowHeat = false
    @State private var oldBrightness: CGFloat?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(spacing: 28) {
                Spacer()
                Text(context.date, format: .dateTime.hour().minute()).font(.system(size: lowHeat ? 52 : 78, weight: .thin, design: .rounded)).foregroundStyle(BergerPalette.amber.opacity(lowHeat ? 0.38 : 0.75))
                Text(bed.status).font(.caption).foregroundStyle(BergerPalette.amber.opacity(0.65))
                Toggle("Dim display for overnight hub", isOn: $lowHeat)
                    .tint(BergerPalette.amber).padding(.horizontal, 24)
                Button("Stop all movement") { bed.stopMovement() }.tint(BergerPalette.warm).buttonStyle(.bordered)
                Spacer()
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(BergerPalette.black)
        }
        .onChange(of: lowHeat) { enabled in
            if enabled {
                if oldBrightness == nil { oldBrightness = UIScreen.main.brightness }
                UIScreen.main.brightness = 0.02
            } else if let oldBrightness {
                UIScreen.main.brightness = oldBrightness
                self.oldBrightness = nil
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if let oldBrightness { UIScreen.main.brightness = oldBrightness }
            oldBrightness = nil
            lowHeat = false
        }
    }
}
