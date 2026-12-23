import AppKit
import G12Core

/// Draws the fine writing area and the straight line preview above all apps. It never takes a click.
@MainActor
final class GuideOverlay {
    private let panels = ScreenPanels<GuideView>(level: .statusBar)

    func show(_ g: Guide) {
        guard g != Guide() else { panels.hide(); return }
        panels.show(on: .infinite) { GuideView() }
        for (view, screen) in panels.views { view.show(g, from: screen.origin) }
    }

    /// Two shape layers: the graphics chip moves them, so the line follows the pen without drawing the whole screen.
    private final class GuideView: NSView {
        private let box = CAShapeLayer(), line = CAShapeLayer()
        override var isFlipped: Bool { true }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for l in [box, line] {
                l.fillColor = nil; l.lineCap = .round
                l.actions = ["path": NSNull()]
                l.contentsScale = 2
                layer?.addSublayer(l)
            }
            box.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor; box.lineWidth = 2
            line.strokeColor = NSColor.controlAccentColor.cgColor; line.lineWidth = 2.5
        }
        required init?(coder: NSCoder) { nil }

        func show(_ g: Guide, from o: CGPoint) {
            let area = g.area.map { CGPath(roundedRect: $0.offsetBy(dx: -o.x, dy: -o.y).insetBy(dx: -3, dy: -3), cornerWidth: 6, cornerHeight: 6, transform: nil) }
            if box.path != area { box.path = area }
            guard let a = g.from, let b = g.to else { line.path = nil; return }
            let p = CGMutablePath()
            p.move(to: CGPoint(x: a.x - o.x, y: a.y - o.y)); p.addLine(to: CGPoint(x: b.x - o.x, y: b.y - o.y))
            line.path = p
        }
    }
}
