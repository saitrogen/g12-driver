import SwiftUI
import G12Core

/// Shows the wheel around the pen. The engine does all the choosing; this is only the picture.
@MainActor
final class WheelOverlay {
    private var panel: NSPanel?
    private let state = WheelState()
    private var size = 0.0

    /// `sheet` gives the tool, color and width in use now.
    func show(_ wheel: Wheel?, sheet: InkSheet) {
        guard let wheel, wheel.isVisible else { panel?.orderOut(nil); state.wheel = nil; return }
        if state.wheel == nil { state.sheet = sheet }
        state.wheel = wheel
        let p = panel ?? makePanel()
        panel = p; size = WheelView.size * wheel.setup.size
        let top = CGDisplayBounds(CGMainDisplayID()).height
        let frame = NSRect(x: wheel.center.x - size / 2, y: top - wheel.center.y - size / 2, width: size, height: size)
        if p.frame != frame { p.setFrame(frame, display: true) }
        if !p.isVisible { p.orderFrontRegardless() }
    }
    private func makePanel() -> NSPanel {
        let p = NSPanel.overlay(level: .statusBar)
        p.contentView = NSHostingView(rootView: WheelView(state: state).frame(maxWidth: .infinity, maxHeight: .infinity))
        return p
    }
    /// Draws an invisible wheel once when drawing starts. The first picture is slow (33 ms), and it must not come while the pen writes.
    func prepare(_ setup: WheelSetup) {
        guard panel == nil else { return }
        let area = CGDisplayBounds(CGMainDisplayID()), p = CGPoint(x: area.midX, y: area.midY)
        var w = Wheel(at: p, in: area, time: 0, setup: setup)
        w.update(CGPoint(x: p.x, y: p.y - setup.outer), at: 1)
        panel = makePanel(); panel?.alphaValue = 0
        show(w, sheet: InkSheet())
        panel?.displayIfNeeded(); CATransaction.flush()
        show(nil, sheet: InkSheet()); panel?.alphaValue = 1
    }
    /// Lets go of the picture when drawing ends.
    func close() { panel?.orderOut(nil); panel?.contentView = nil; panel = nil; state.wheel = nil }
}

@MainActor
final class WheelState: ObservableObject {
    @Published var wheel: Wheel?
    var sheet = InkSheet()
    init(wheel: Wheel? = nil, sheet: InkSheet = InkSheet()) { self.wheel = wheel; self.sheet = sheet }
}

struct WheelView: View {
    @ObservedObject var state: WheelState
    /// The whole picture of a wheel with size 1.
    static let size = 440.0
    private static let ring = 50.0, outer = 118.0

    var body: some View {
        if let w = state.wheel {
            let s = w.setup
            ZStack {
                Circle().fill(Color(white: 0.1).opacity(0.94)).frame(width: 2 * Wheel.inner, height: 2 * Wheel.inner)
                    .overlay(Circle().stroke(.white.opacity(0.18)))
                    .shadow(color: .black.opacity(0.35), radius: 10)
                ForEach(s.groups.indices, id: \.self) { g in group(s.groups[g].kind, on: w.group == g, dim: w.item != nil && w.group != g).offset(place(Self.ring, s.angle(group: g))) }
                Circle().fill(Color(white: 0.2)).frame(width: 2 * Wheel.deadZone - 4, height: 2 * Wheel.deadZone - 4)
                    .overlay(Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(w.group == nil ? 0.9 : 0.4)))
                if w.isOpen, let g = w.group {
                    ForEach(s.groups[g].items.indices, id: \.self) { i in
                        item(s.groups[g].items[i], on: w.item == i).offset(place(Self.outer, s.angle(group: g, item: i)))
                    }
                    if let a = w.action { name(a).offset(place(182, s.angle(group: g, item: w.item))) }
                } else if let g = w.group {
                    label(s.groups[g].title).offset(place(108, s.angle(group: g)))
                }
            }
            .frame(width: Self.size, height: Self.size).scaleEffect(s.size).frame(width: Self.size * s.size, height: Self.size * s.size)
            .environment(\.colorScheme, .dark)
        }
    }

    private func place(_ r: Double, _ degrees: Double) -> CGSize {
        let a = degrees * .pi / 180
        return CGSize(width: r * sin(a), height: -r * cos(a))
    }

    private func group(_ k: WheelSetup.Kind, on: Bool, dim: Bool) -> some View {
        Image(systemName: k.symbol).font(.system(size: 16, weight: .semibold))
            .foregroundStyle(k == .color ? Color(nsColor: InkView.color(state.sheet.color)) : .white).opacity(dim ? 0.35 : 1)
            .frame(width: 38, height: 38)
            .background(on ? Color.accentColor.opacity(k == .color ? 0.45 : 1) : .clear, in: Circle())
    }

    private func item(_ a: Action, on: Bool) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.1).opacity(0.94)).shadow(color: .black.opacity(0.35), radius: 6)
            Circle().stroke(on ? .white : isInUse(a) ? Color.accentColor : .white.opacity(0.18), lineWidth: on || isInUse(a) ? 3 : 1)
            WheelFace(action: a)
        }
        .frame(width: 46, height: 46).scaleEffect(on ? 1.18 : 1)
    }

    private func name(_ a: Action) -> some View { label(WheelFace.name(a)) }
    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5).background(Color(white: 0.1).opacity(0.94), in: Capsule())
    }

    private func isInUse(_ a: Action) -> Bool {
        guard case let .ink(c) = a else { return false }
        let s = state.sheet
        if let color = WheelFace.colors[c] { return s.color == color }
        switch c {
        case .pen: return s.tool == .pen
        case .marker: return s.tool == .marker
        case .fading: return s.tool == .fading
        case .eraser: return s.tool == .eraser
        case .freehand: return s.shape == nil
        case .line: return s.shape == .line
        case .arrow: return s.shape == .arrow
        case .box: return s.shape == .box
        case .circle: return s.shape == .circle
        default: return false
        }
    }
}

extension WheelSetup.Kind {
    var symbol: String {
        switch self { case .color: "paintpalette.fill"; case .tool: "pencil.tip"; case .shape: "square.on.circle"; case .width: "lineweight"; case .edit: "arrow.uturn.backward" }
    }
}

/// The picture of one item.
struct WheelFace: View {
    let action: Action
    static func name(_ a: Action) -> String { a == .drawOnScreen ? "Done" : a.title }

    var body: some View {
        if case let .ink(c) = action, let color = Self.colors[c] {
            Circle().fill(Color(nsColor: InkView.color(color))).padding(8).overlay(Circle().stroke(.white.opacity(0.3)).padding(8))
        } else if case let .ink(c) = action, let w = Self.widths[c] {
            Capsule().fill(.white).frame(width: 26, height: w)
        } else {
            Image(systemName: Self.symbol(action)).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
        }
    }

    static let colors: [InkCommand: InkColor] = [.red: .red, .blue: .blue, .green: .green, .yellow: .yellow, .black: .black, .white: .white]
    private static let widths: [InkCommand: Double] = [.thin: 1.5, .medium: 3.5, .thick: 7, .extraThick: 12]
    private static func symbol(_ a: Action) -> String {
        guard case let .ink(c) = a else { return "checkmark" }
        return switch c {
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .fading: "sparkles"
        case .eraser: "eraser.fill"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .clear: "trash"
        case .freehand: "scribble"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .circle: "circle"
        default: "questionmark"
        }
    }
}
