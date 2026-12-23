import AppKit

/// One clear panel on each screen. macOS shows a window on one screen only, so a single big panel does not work.
@MainActor
final class ScreenPanels<Content: NSView> {
    private(set) var views: [(view: Content, bounds: CGRect)] = []
    private var panels: [NSPanel] = []
    private let level: NSWindow.Level

    init(level: NSWindow.Level) { self.level = level }

    /// `area` is in Core Graphics points. Each view gets the bounds of its own screen in the same points.
    func show(on area: CGRect, make: () -> Content) {
        let screens = NSScreen.screens.compactMap { s -> (NSRect, CGRect)? in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let b = CGDisplayBounds(n), common = b.intersection(area)
            return common.isNull || common.isEmpty ? nil : (s.frame, b)
        }
        if screens.map(\.1) == views.map(\.bounds) { return }
        hide()
        for (frame, bounds) in screens {
            let p = NSPanel.overlay(level: level), v = make()
            p.contentView = v
            p.setFrame(frame, display: false)
            p.orderFrontRegardless()
            panels.append(p); views.append((v, bounds))
        }
    }
    /// Lets go of the panels, because each one holds a picture as large as its screen.
    func hide() {
        for p in panels { p.orderOut(nil); p.contentView = nil }
        panels = []; views = []
    }
}
