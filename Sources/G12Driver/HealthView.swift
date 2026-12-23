import SwiftUI
import G12Core

/// What the tablet really sends, and the calibration.
struct HealthView: View {
    @ObservedObject var model: Model

    var body: some View {
        let h = model.health, p = h.pen
        Form {
            Section {
                row("Pen reports", p.rate > 0 ? "\(Int(p.rate.rounded())) a second" : "–", "normal: about 167")
                row("Lost while writing", p.reports > 0 ? share(p) : "–", "a gap in the pen data; the line stays connected")
                row("Longest gap while writing", p.longestGap > 0 ? ms(p.longestGap) : "–", "normal: 6 ms")
                row("Delay from USB to driver", p.reports > 0 ? "\(ms(p.averageDelay)), longest \(ms(p.longestDelay))" : "–", "how long the pen data waits")
                row("Button bounces", "\(h.bounces)", "false presses that the driver removed; a rising number means a worn button")
                row("Hardest press", p.hardest.map { $0 < 1450 ? "\(Int(min(Double(1450 - $0) / model.settings.firmness, 1) * 100))%" : "–" } ?? "–", "100% = the thickest line")
            } header: { Text("Since the tablet was connected") } footer: { Note("Write for a few seconds to fill in the values. The log gets one line for each minute of use.") }
            Section {
                if model.calibrating {
                    Text("Slide the pen slowly along all four edges of the drawing area. Go as far out as the pen works.")
                    edges(h.reach ?? Reach(left: 2048, right: 2048, top: 2048, bottom: 2048), seen: h.reach != nil)
                    HStack {
                        Button("Save") { model.endCalibration(save: true) }.disabled(!(h.reach?.isValid ?? false))
                        Button("Cancel") { model.endCalibration(save: false) }
                    }
                } else {
                    row("Tablet area", model.settings.reach == .full ? "Not calibrated" : "Calibrated", "makes the edges of the tablet meet the edges of the screen")
                    HStack {
                        Button("Calibrate…") { model.startCalibration() }
                        if model.settings.reach != .full { Button("Reset") { model.settings.reach = .full } }
                    }
                }
            } header: { Text("Calibration") }
        }
        .onDisappear { if model.calibrating { model.endCalibration(save: false) } }
        .task { while !Task.isCancelled { model.readHealth(); try? await Task.sleep(for: .seconds(0.3)) } }
    }

    private func edges(_ r: Reach, seen: Bool) -> some View {
        Grid(horizontalSpacing: 24, verticalSpacing: 6) {
            GridRow { edge("Left", seen && r.left <= 400); edge("Right", seen && r.right >= 3696) }
            GridRow { edge("Top", seen && r.top <= 400); edge("Bottom", seen && r.bottom >= 3696) }
        }
    }
    private func edge(_ name: String, _ done: Bool) -> some View {
        Label(name, systemImage: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : .secondary)
    }
    private func share(_ p: PenMonitor) -> String { "\(p.lost) of \(p.reports)" }
    private func ms(_ s: Double) -> String { String(format: s < 0.01 ? "%.1f ms" : "%.0f ms", s * 1000) }
    private func row(_ name: String, _ value: String, _ help: String) -> some View {
        LabeledContent { Text(value).monospacedDigit() } label: { Text(name); Text(help) }
    }
}
