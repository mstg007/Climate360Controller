import SwiftUI

struct MovementHoldButton: View {
    @ObservedObject var bed: BedBluetoothManager
    let side: BedSide
    let actuator: String
    let up: Bool
    let title: String
    @State private var pressed = false

    var body: some View {
        Label(title, systemImage: up ? "arrow.up" : "arrow.down")
            .font(.headline)
            .foregroundStyle(pressed ? BergerPalette.black : BergerPalette.amber)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(pressed ? BergerPalette.amber : BergerPalette.border, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pressed ? BergerPalette.amber : BergerPalette.border, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        bed.beginMovementHold(side, actuator: actuator, up: up)
                    }
                }
                .onEnded { _ in release() })
            .onDisappear { release() }
            .accessibilityLabel("\(title), hold to move and release to stop")
            .accessibilityAddTraits(.isButton)
    }

    private func release() {
        guard pressed else { return }
        pressed = false
        bed.endMovementHold()
    }
}
