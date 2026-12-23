import AppKit
import G12Core

/// The clear sheet above all apps. The mouse and trackpad go through it.
@MainActor
final class InkOverlay {
    private var panel: NSPanel?
    private let view = InkView()

    /// `screen` is the part that the tablet covers, in Core Graphics points.
    func start(on screen: CGRect) {
        let p = panel ?? NSPanel.overlay(level: .init(NSWindow.Level.statusBar.rawValue - 1)) // below the button names
        if panel == nil { panel = p; p.contentView = view }
        view.sheet = InkSheet(); view.time = 0
        place(on: screen)
        p.orderFrontRegardless()
    }
    func stop() { panel?.orderOut(nil); view.sheet = InkSheet() }

    func place(on screen: CGRect) {
        let top = CGDisplayBounds(CGMainDisplayID()).height, all = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        view.origin = CGPoint(x: all.minX, y: top - all.maxY); view.screen = screen
        if panel?.frame != all { panel?.setFrame(all, display: false) }
        view.needsDisplay = true
    }

    func show(_ sheet: InkSheet, time: Double) { view.update(sheet, time: time) }
}

final class InkView: NSView {
    var sheet = InkSheet(), time = 0.0, screen = CGRect.zero
    /// Top left corner of this view in Core Graphics points.
    var origin = CGPoint.zero
    override var isFlipped: Bool { true }

    func update(_ new: InkSheet, time t: Double) {
        let old = sheet
        sheet = new; time = t
        if let area = Self.changed(old, new) {
            if !area.isNull { setNeedsDisplay(area.offsetBy(dx: -origin.x, dy: -origin.y)) }
        } else { needsDisplay = true }
    }

    /// The part to draw again, in Core Graphics points. nil = everything (undo, erase, another tool).
    static func changed(_ old: InkSheet, _ new: InkSheet) -> CGRect? {
        guard old.tool == new.tool, old.color == new.color else { return nil }
        func box(_ s: InkStroke, from i: Int = 0) -> CGRect {
            let reach = lineWidth(s, 1) / 2 + 3
            return s.points[max(i, 0)...].reduce(CGRect.null) { $0.union(CGRect(origin: $1.at, size: .zero)) }.insetBy(dx: -reach, dy: -reach)
        }
        let a = old.strokes.filter { $0.tool != .fading }, b = new.strokes.filter { $0.tool != .fading }
        var area = (old.strokes + new.strokes).filter { $0.tool == .fading }.reduce(CGRect.null) { $0.union(box($1)) }
        if let last = b.last, b.count == a.count + 1, last.endedAt == nil { area = area.union(box(last)) } // a new stroke
        else if a.count != b.count { return nil }
        else if let x = a.last, let y = b.last, y.points.count != x.points.count { area = area.union(box(y, from: x.points.count - 1)) } // it grew
        return area
    }

    static func lineWidth(_ s: InkStroke, _ pressure: Double) -> Double { s.tool == .marker ? s.width * 5 : s.width * (0.4 + 1.1 * pressure) }
    static func color(_ c: InkColor) -> NSColor {
        c == .red ? NSColor(srgbRed: 1, green: 0.2, blue: 0.2, alpha: 1) : NSColor(srgbRed: 0.1, green: 0.5, blue: 1, alpha: 1)
    }

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(dirty)
        c.saveGState()
        c.translateBy(x: -origin.x, y: -origin.y)
        c.setLineCap(.round); c.setLineJoin(.round)
        let near = dirty.offsetBy(dx: origin.x, dy: origin.y)
        for s in sheet.strokes {
            let reach = Self.lineWidth(s, 1) / 2 + 2
            draw(s, in: c, near: near.insetBy(dx: -reach, dy: -reach))
        }
        c.restoreGState()
        drawFrame(dirty)
    }

    /// Draws only the parts of the stroke in `near`, so a full page does not slow the pen.
    private func draw(_ s: InkStroke, in c: CGContext, near: CGRect) {
        func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool {
            max(a.x, b.x) >= near.minX && min(a.x, b.x) <= near.maxX && max(a.y, b.y) >= near.minY && min(a.y, b.y) <= near.maxY
        }
        guard zip(s.points, s.points.dropFirst()).contains(where: { isNear($0.at, $1.at) }) || (s.points.count == 1 && isNear(s.points[0].at, s.points[0].at)) else { return }
        c.setStrokeColor(Self.color(s.color).cgColor)
        // One layer for each stroke, so a see-through stroke does not get darker where it crosses itself.
        let alpha = s.tool == .marker ? 0.35 : sheet.opacity(of: s, time: time)
        if alpha < 1 { c.saveGState(); c.setAlpha(alpha); c.beginTransparencyLayer(auxiliaryInfo: nil) }
        let p = s.points
        if s.tool == .marker || p.count == 1 {
            c.setLineWidth(Self.lineWidth(s, p[0].pressure))
            c.move(to: p[0].at)
            if p.count == 1 { c.addLine(to: p[0].at) } else { p.dropFirst().forEach { c.addLine(to: $0.at) } }
            c.strokePath()
        } else {
            for (a, b) in zip(p, p.dropFirst()) where isNear(a.at, b.at) {
                c.setLineWidth(Self.lineWidth(s, (a.pressure + b.pressure) / 2))
                c.move(to: a.at); c.addLine(to: b.at); c.strokePath()
            }
        }
        if alpha < 1 { c.endTransparencyLayer(); c.restoreGState() }
    }

    /// A frame in the current color and a small label, so it is always clear that drawing is on.
    private func drawFrame(_ dirty: NSRect) {
        let area = screen.offsetBy(dx: -origin.x, dy: -origin.y)
        Self.color(sheet.color).withAlphaComponent(0.9).setStroke()
        let frame = NSBezierPath(rect: area.insetBy(dx: 1.5, dy: 1.5)); frame.lineWidth = 3; frame.stroke()
        let tool = switch sheet.tool { case .pen: "Pen"; case .marker: "Marker"; case .fading: "Fading Ink"; case .eraser: "Eraser" }
        let text = NSAttributedString(string: "Drawing: \(tool)", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
        let size = text.size(), box = NSRect(x: area.maxX - size.width - 32, y: area.maxY - size.height - 22, width: size.width + 20, height: size.height + 10)
        guard box.intersects(dirty) else { return }
        Self.color(sheet.color).setFill(); NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        text.draw(at: NSPoint(x: box.minX + 10, y: box.minY + 5))
    }
}
