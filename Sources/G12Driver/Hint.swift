import SwiftUI
import G12Core

/// Shows what a tablet button does, at the bottom of the screen. It never takes a click or the keyboard.
@MainActor
final class Hint {
    private var panel: NSPanel?
    private var hide: Task<Void, Never>?

    func show(slot: Int, action: Action, group: String) {
        let view = NSHostingView(rootView: HintView(slot: slot, action: action, group: group))
        let size = view.fittingSize
        let p = panel ?? NSPanel.overlay(level: .statusBar)
        panel = p
        p.contentView = view
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        p.setFrame(NSRect(x: area.midX - size.width / 2, y: area.minY + 60, width: size.width, height: size.height), display: true)
        NSAnimationContext.beginGrouping(); NSAnimationContext.current.duration = 0 // stops a running fade
        p.animator().alphaValue = 1
        NSAnimationContext.endGrouping()
        p.orderFrontRegardless()
        hide?.cancel()
        hide = Task { [weak p] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled, let p else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 0 }
            if !Task.isCancelled { p.orderOut(nil); p.contentView = nil }
        }
    }
}

struct HintView: View {
    let slot: Int, action: Action, group: String
    var body: some View {
        HStack(spacing: 14) {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<6, id: \.self) { r in
                    GridRow {
                        ForEach(0..<2, id: \.self) { c in
                            RoundedRectangle(cornerRadius: 1.5).fill(r * 2 + c == slot ? Color.accentColor : .white.opacity(0.25)).frame(width: 12, height: 6)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(action.title).font(.title2.weight(.semibold))
                    if let s = action.shortcut { Text(s).font(.title3).foregroundStyle(.white.opacity(0.65)) }
                }
                Text(group).font(.callout).foregroundStyle(.white.opacity(0.65))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16))
        .fixedSize()
    }
}
