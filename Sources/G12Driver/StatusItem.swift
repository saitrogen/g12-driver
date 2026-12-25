import Combine
import SwiftUI
import G12Core

/// The pen icon in the menu bar. Point at it: a picture of all buttons for the app in use. Click it: the menu.
/// OpenBoard removes the menu bar. There, the top edge of the screen shows the picture.
@MainActor
final class StatusItem: NSObject, NSMenuDelegate {
    private let model: Model
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var panel: NSPanel?
    private var pending: Task<Void, Never>?
    private var changes: AnyCancellable?
    private var moves: Any?
    private var atEdge = false
    private var shownStatus = ""

    init(model: Model) {
        self.model = model
        super.init()
        menu.delegate = self; menu.autoenablesItems = false
        item.menu = menu
        item.button?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        changes = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.updateIcon() }
        updateIcon()
        moves = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
    }

    private func pointerMoved() {
        let p = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { p.x >= $0.frame.minX && p.x < $0.frame.maxX && p.y <= $0.frame.maxY && p.y >= $0.frame.maxY - 2 }
        if let screen, !atEdge, NSApp.currentSystemPresentationOptions.contains(.hideMenuBar) {
            atEdge = true
            later(0.3) { $0.showMap(under: NSRect(x: p.x, y: screen.frame.maxY, width: 0, height: 0), on: screen) }
        } else if screen == nil, atEdge {
            atEdge = false; hideMap()
        }
    }

    private func updateIcon() {
        guard model.status != shownStatus else { return }
        shownStatus = model.status
        let name = model.working ? "pencil.tip.crop.circle" : "pencil.tip.crop.circle.badge.minus"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "G12 Tablet: \(model.status)")
    }

    // MARK: Picture

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        later(0.2) { me in
            guard let b = me.item.button, let w = b.window, let screen = w.screen ?? NSScreen.main else { return }
            me.showMap(under: w.convertToScreen(b.convert(b.bounds, to: nil)), on: screen)
        }
    }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) { hideMap() }

    /// Waits a moment, so the picture does not flash when the pointer only passes by.
    private func later(_ seconds: Double, _ work: @escaping @MainActor (StatusItem) -> Void) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, let self { work(self) }
        }
    }

    private func hideMap() { pending?.cancel(); panel?.orderOut(nil); panel?.contentView = nil }

    private func showMap(under icon: NSRect, on screen: NSScreen) {
        let p = panel ?? NSPanel.overlay(level: .popUpMenu)
        panel = p
        let view = NSHostingView(rootView: ButtonMap(model: model))
        let size = view.fittingSize, screen = screen.frame
        p.contentView = view
        let x = max(screen.minX + 8, min(icon.midX - size.width / 2, screen.maxX - size.width - 8))
        p.setFrame(NSRect(x: x, y: icon.minY - size.height - 6, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) { hideMap() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = menu.addItem(withTitle: model.status, action: nil, keyEquivalent: ""); status.isEnabled = false
        let group = menu.addItem(withTitle: "Buttons: \(model.groupName)", action: nil, keyEquivalent: ""); group.isEnabled = false
        if model.oldDriverRunning { add("Quit Old Driver") { $0.quitOldDriver() } }
        if !model.trusted { add("Allow Accessibility…") { $0.askForPermission() } }
        if !model.canRead { add("Allow Input Monitoring…") { $0.openInputMonitoring() } }
        if model.needsRestart { add("Restart G12 Driver") { $0.restart() } }
        menu.addItem(.separator())
        if model.drawing { add("Stop Drawing") { $0.stopDrawing() } }
        add("Show Button Names", on: model.settings.showsNames) { $0.settings.showsNames.toggle() }
        add("Pause", on: model.paused) { $0.paused.toggle() }
        add("Tutorial…") { $0.openTutorial() }
        if let doing = model.updater.activity { menu.addItem(withTitle: doing, action: nil, keyEquivalent: "").isEnabled = false }
        else { add("Check for Updates…") { $0.updater.check() } }
        add("Settings…", key: ",") { _ in Self.openSettings() }
        menu.addItem(.separator())
        add("Quit G12 Driver", key: "q") { _ in NSApp.terminate(nil) }
    }

    private func add(_ title: String, key: String = "", on: Bool = false, _ work: @escaping @MainActor (Model) -> Void) {
        let i = menu.addItem(withTitle: title, action: #selector(run(_:)), keyEquivalent: key)
        i.target = self; i.state = on ? .on : .off; i.representedObject = work
    }
    @objc private func run(_ sender: NSMenuItem) { (sender.representedObject as? @MainActor (Model) -> Void)?(model) }

    /// SwiftUI opens its settings window only from its own menu item, so this presses that item.
    static func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        guard let app = NSApp.mainMenu?.items.first?.submenu, let i = app.items.firstIndex(where: { $0.keyEquivalent == "," }) else {
            return Log.write("The settings menu item is missing")
        }
        app.performActionForItem(at: i)
    }
}

/// All buttons for the app in front.
struct ButtonMap: View {
    @ObservedObject var model: Model
    var body: some View {
        MapCard(icon: model.frontIcon, app: model.frontName, group: model.groupName, problem: model.working ? nil : model.status, set: model.buttons, pressed: model.pressed, drawing: model.drawing)
    }
}

/// The picture of the tablet with a title. The tutorial shows it too.
struct MapCard: View {
    let icon: NSImage?, app: String, group: String
    /// Why the tablet does not work. nil = it works.
    let problem: String?
    let set: G12Core.Settings.ButtonSet, pressed: Set<Int>
    var drawing = false
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
                Text(app).font(.headline)
                Text(group).font(.callout).foregroundStyle(.white.opacity(0.6))
                Spacer()
                if let problem { Text(problem).font(.callout).foregroundStyle(.orange) }
            }
            TabletPicture(action: { $0 > 100 ? set.penButtons[$0 - 101] : set.tabletButtons[$0] }, hold: { set.holdButtons[$0] }, pressed: pressed, selected: .constant(-1), drawing: drawing)
        }
        .foregroundStyle(.white)
        .frame(width: 580).padding(16)
        .background(Color(white: 0.08).opacity(0.96), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.15)))
        .environment(\.colorScheme, .dark)
    }
}

extension NSPanel {
    /// A see-through panel that never takes a click or the keyboard.
    static func overlay(level: NSWindow.Level) -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = level
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        return p
    }
}
