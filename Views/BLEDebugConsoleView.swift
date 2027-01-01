import SwiftUI

struct BLEDebugConsoleView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @State private var raw = ""
    var body: some View {
        NavigationStack {
            VStack {
                if bed.hasSavedBed { Button("Forget saved bed and scan again") { bed.forgetBed() }.font(.caption) }
                HStack { TextField("Full Fuzion frame hex", text: $raw).textInputAutocapitalization(.characters).font(.system(.caption, design: .monospaced)); Button("Send") { bed.rawHex(raw) }.disabled(raw.isEmpty || !bed.connected) }.padding()
                List(bed.log.reversed()) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(item.date.formatted(date: .omitted, time: .standard)) · \(item.direction)").font(.caption).foregroundStyle(item.direction.hasPrefix("TX") ? BergerPalette.amber : BergerPalette.cool)
                        Text(item.detail).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }.bergerFormStyle().navigationTitle("BLE Console")
        }
    }
}
