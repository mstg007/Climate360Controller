import SwiftUI
import UIKit

struct BLEDebugConsoleView: View {
    @EnvironmentObject var bed: BedBluetoothManager
    @State private var raw = ""
    @State private var exportURL: URL?
    @State private var showingExport = false
    @State private var exportError: String?
    var body: some View {
        NavigationView {
            VStack {
                Text("Setup: \(bed.setupPhase.rawValue)").font(.headline)
                Text(bed.status).font(.caption)
                Button("Share sanitized Bluetooth diagnostics") {
                    do { exportURL = try bed.exportDiagnostics(); showingExport = true }
                    catch { exportError = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent)
                if bed.hasSavedBed { Button("Forget saved bed and scan again") { bed.forgetBed() }.font(.caption) }
                HStack { TextField("Full Fuzion frame hex", text: $raw).textInputAutocapitalization(.characters).font(.system(.caption, design: .monospaced)); Button("Send") { bed.rawHex(raw) }.disabled(raw.isEmpty || !bed.connected) }.padding()
                List(bed.log.reversed()) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(item.date.formatted(date: .omitted, time: .standard)) · \(item.direction)").font(.caption).foregroundStyle(item.direction.hasPrefix("TX") ? BergerPalette.amber : BergerPalette.cool)
                        Text(item.detail).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }
            .bergerFormStyle()
            .navigationTitle("BLE Console")
            .sheet(isPresented: $showingExport) {
                if let exportURL { DiagnosticShareSheet(items: [exportURL]) }
            }
            .alert("Could not export diagnostics", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
                Button("OK") { exportError = nil }
            } message: { Text(exportError ?? "") }
        }
    }
}

private struct DiagnosticShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
