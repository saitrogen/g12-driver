import SwiftUI
import G12Core

/// The G12 as it lies on the desk: cable and light at the top left, 2 x 6 buttons, writing area, pen.
struct TabletPicture: View {
    /// What a slot does. Slots: 0-11 = tablet, 101 and 102 = pen (lower, upper).
    let action: (Int) -> Action
    /// What a tablet button does when it stays down. .none = nothing special.
    let hold: (Int) -> Action
    let pressed: Set<Int>
    @Binding var selected: Int
    var drawing = false

    var body: some View {
        HStack(spacing: 0) {
            Capsule().fill(.gray.opacity(0.6)).frame(width: 16, height: 9).frame(maxHeight: .infinity, alignment: .top).padding(.top, 30) // cable
            HStack(spacing: 18) {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<6, id: \.self) { r in GridRow { key(r * 2); key(r * 2 + 1) } }
                }
                writingArea
            }
            .padding(.horizontal, 16).padding(.vertical, 22)
            .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
            .overlay(alignment: .topLeading) { Capsule().fill(.blue).frame(width: 22, height: 4).padding(.leading, 44).padding(.top, 5) } // light
        }
        .frame(height: 300)
    }

    private func key(_ slot: Int) -> some View {
        Button { selected = slot } label: { KeyFace(action: action(slot), hold: hold(slot), done: drawing, pressed: pressed.contains(slot), selected: selected == slot).frame(width: 118) }
            .buttonStyle(.plain).accessibilityLabel("Tablet button \(slot + 1): \(action(slot).title)\(hold(slot) == .none ? "" : ", hold: \(hold(slot).title)")")
    }

    private var writingArea: some View {
        ZStack {
            Corners().stroke(.white.opacity(0.35), lineWidth: 1.5)
            HStack(alignment: .center, spacing: 0) {
                PenShape(pressed: pressed, selected: selected).frame(width: 26, height: 210)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach([102, 101], id: \.self) { slot in
                        Button { selected = slot } label: {
                            HStack(spacing: 0) {
                                Rectangle().fill(.white.opacity(0.35)).frame(width: 14, height: 1)
                                KeyFace(action: action(slot), pressed: pressed.contains(slot), selected: selected == slot).frame(width: 112, height: 36)
                            }
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(slot == 102 ? "Upper" : "Lower") pen button: \(action(slot).title)")
                    }
                }.offset(y: 28)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct KeyFace: View {
    let action: Action
    var hold = Action.none
    /// While drawing, the same action ends the drawing.
    var done = false
    let pressed: Bool, selected: Bool
    var body: some View {
        VStack(spacing: 0) {
            Text(done && action == .drawOnScreen ? "Done" : action.title).font(.system(size: 11, weight: .medium)).foregroundStyle(action == .none ? .white.opacity(0.4) : .white)
            if hold != .none { Text("Hold: \(done && hold == .drawOnScreen ? "Done" : hold.title)").font(.system(size: 9.5)).foregroundStyle(pressed ? .white : Color(red: 0.55, green: 0.78, blue: 1)) }
            else if let s = action.shortcut { Text(s).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)) }
        }
        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pressed ? Color.accentColor : Color(white: 0.24), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

private struct Corners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let n = 14.0
        for (x, y, dx, dy) in [(r.minX, r.minY, n, n), (r.maxX, r.minY, -n, n), (r.minX, r.maxY, n, -n), (r.maxX, r.maxY, -n, -n)] {
            p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy))
        }
        return p
    }
}

/// The pen, tip down, with its two buttons.
private struct PenShape: View {
    let pressed: Set<Int>, selected: Int
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10).fill(Color(white: 0.32))
                VStack(spacing: 5) { button(102); button(101) }.offset(y: 40)
            }.frame(width: 20)
            Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 20, y: 0)); p.addLine(to: CGPoint(x: 10, y: 30)); p.closeSubpath() }
                .fill(Color(white: 0.45)).frame(width: 20, height: 30)
        }
    }
    private func button(_ slot: Int) -> some View {
        Capsule().fill(pressed.contains(slot) || selected == slot ? Color.accentColor : .black.opacity(0.6)).frame(width: 7, height: 36)
    }
}
