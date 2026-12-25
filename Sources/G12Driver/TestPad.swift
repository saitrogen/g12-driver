import SwiftUI
import G12Core

/// A small page to test pressure and smoothing. It gets the same events as any other app.
struct TestPad: NSViewRepresentable {
    /// Change this value to clear the page.
    let page: Int
    /// The practice page of the tutorial: no paper of its own, and the tutorial sees each point.
    var tutorial: Tutorial?
    let onPressure: (Double) -> Void

    func makeNSView(context: Context) -> Pad { let v = Pad(); v.tutorial = tutorial; tutorial?.pad = v; return v }
    func updateNSView(_ v: Pad, context: Context) {
        v.onPressure = onPressure
        if v.page != page { v.page = page; v.clear() }
    }

    final class Pad: NSView {
        var page = 0, onPressure: (Double) -> Void = { _ in }
        weak var tutorial: Tutorial?
        private(set) var lines: [[(at: CGPoint, pressure: Double)]] = []
        private var undone: [[(at: CGPoint, pressure: Double)]] = []
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        func clear() { lines = []; undone = []; needsDisplay = true }
        func undo() { if let l = lines.popLast() { undone.append(l); needsDisplay = true } }
        func redo() { if let l = undone.popLast() { lines.append(l); needsDisplay = true } }
        override func mouseDown(with e: NSEvent) { undone = []; lines.append([]); add(e); tell(.down, e) }
        override func mouseDragged(with e: NSEvent) { add(e); tell(.move, e) }
        override func mouseUp(with e: NSEvent) { onPressure(0); tell(.up, e) }
        override func mouseMoved(with e: NSEvent) { tell(.hover, e) }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            if tutorial != nil { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
        }

        private func tell(_ phase: Practice.Phase, _ e: NSEvent) {
            guard let tutorial, let p = Self.screenPoint(e.locationInWindow, window) else { return }
            tutorial.touched(phase, p, pressure: Double(e.pressure), isPen: e.subtype == .tabletPoint)
        }
        /// Core Graphics points, as in the driver: from the top left of the main screen.
        private static func screenPoint(_ p: CGPoint, _ w: NSWindow?) -> CGPoint? {
            w.map { let q = $0.convertPoint(toScreen: p); return CGPoint(x: q.x, y: CGDisplayBounds(CGMainDisplayID()).height - q.y) }
        }
        /// Where the targets of the practice page begin. They are in the middle of the page.
        var origin: CGPoint? {
            let s = PracticePlan.size
            return Self.screenPoint(convert(CGPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2), to: nil), window)
        }

        private func add(_ e: NSEvent) {
            guard !lines.isEmpty else { return }
            lines[lines.count - 1].append((convert(e.locationInWindow, from: nil), Double(e.pressure)))
            if lines.count > 1, lines.reduce(0, { $0 + $1.count }) > 6000 { lines.removeFirst() }
            onPressure(Double(e.pressure)); needsDisplay = true
        }

        override func draw(_ dirty: NSRect) {
            let ink = tutorial == nil ? NSColor.textColor : .black
            if tutorial == nil { NSColor.textBackgroundColor.setFill(); bounds.fill() }
            ink.setStroke(); ink.setFill()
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
