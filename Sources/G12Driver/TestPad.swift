import SwiftUI

/// A small page to test pressure and smoothing. It gets the same events as any other app.
struct TestPad: NSViewRepresentable {
    /// Change this value to clear the page.
    let page: Int
    let onPressure: (Double) -> Void

    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ v: Pad, context: Context) {
        v.onPressure = onPressure
        if v.page != page { v.page = page; v.clear() }
    }

    final class Pad: NSView {
        var page = 0, onPressure: (Double) -> Void = { _ in }
        private var lines: [[(at: CGPoint, pressure: Double)]] = []
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        func clear() { lines = []; needsDisplay = true }
        override func mouseDown(with e: NSEvent) { lines.append([]); add(e) }
        override func mouseDragged(with e: NSEvent) { add(e) }
        override func mouseUp(with e: NSEvent) { onPressure(0) }

        private func add(_ e: NSEvent) {
            guard !lines.isEmpty else { return }
            lines[lines.count - 1].append((convert(e.locationInWindow, from: nil), Double(e.pressure)))
            if lines.count > 1, lines.reduce(0, { $0 + $1.count }) > 6000 { lines.removeFirst() }
            onPressure(Double(e.pressure)); needsDisplay = true
        }

        override func draw(_ dirty: NSRect) {
            NSColor.textBackgroundColor.setFill(); bounds.fill()
            NSColor.textColor.setStroke(); NSColor.textColor.setFill()
            for line in lines {
                if line.count == 1, let p = line.first {
                    let r = Self.width(p.pressure) / 2
                    NSBezierPath(ovalIn: NSRect(x: p.at.x - r, y: p.at.y - r, width: 2 * r, height: 2 * r)).fill()
                }
                for (a, b) in zip(line, line.dropFirst()) {
                    let path = NSBezierPath()
                    path.lineWidth = Self.width(b.pressure); path.lineCapStyle = .round
                    path.move(to: a.at); path.line(to: b.at); path.stroke()
                }
            }
        }
        private static func width(_ pressure: Double) -> Double { 0.8 + 7 * pressure }
    }
}
