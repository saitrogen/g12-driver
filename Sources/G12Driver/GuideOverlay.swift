import AppKit
import G12Core

/// Draws the fine writing area and the straight line preview above all apps. It never takes a click.
@MainActor
final class GuideOverlay {
    private var panel: NSPanel?
    private let view = GuideView()

    func show(_ g: Guide) {
        guard g != Guide() else { panel?.orderOut(nil); return }
        // Core Graphics counts from the top of the main screen, AppKit from its bottom.
        let top = CGDisplayBounds(CGMainDisplayID()).height
        let all = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - all.minX, y: top - p.y - all.minY) }
        view.area = g.area.map { a in let c = flip(CGPoint(x: a.minX, y: a.maxY)); return NSRect(x: c.x, y: c.y, width: a.width, height: a.height) }
        view.line = g.from.flatMap { f in g.to.map { (flip(f), flip($0)) } }
        view.needsDisplay = true
        let p = panel ?? NSPanel.overlay(level: .statusBar)
        if panel == nil { panel = p; p.contentView = view }
        if p.frame != all { p.setFrame(all, display: true) }
        if !p.isVisible { p.orderFrontRegardless() }
    }

    private final class GuideView: NSView {
        var area: NSRect?, line: (CGPoint, CGPoint)?
        override func draw(_ dirty: NSRect) {
            if let area {
                let box = NSBezierPath(roundedRect: area.insetBy(dx: -3, dy: -3), xRadius: 6, yRadius: 6)
                NSColor.controlAccentColor.withAlphaComponent(0.8).setStroke(); box.lineWidth = 2; box.stroke()
            }
            if let (a, b) = line {
                let path = NSBezierPath(); path.move(to: a); path.line(to: b)
                path.lineCapStyle = .round; path.lineWidth = 2.5
                NSColor.controlAccentColor.setStroke(); path.stroke()
            }
        }
    }
}
