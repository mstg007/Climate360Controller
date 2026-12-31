import SwiftUI

struct NightstandClockView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(spacing: 28) {
                Spacer()
                Text(context.date, format: .dateTime.hour().minute()).font(.system(size: 78, weight: .thin, design: .rounded)).foregroundStyle(.red.opacity(0.65))
                Text(bed.status).font(.caption).foregroundStyle(.orange.opacity(0.55))
                Button("Stop all movement") { bed.stopMovement() }.tint(.red.opacity(0.6)).buttonStyle(.bordered)
                Spacer()
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
