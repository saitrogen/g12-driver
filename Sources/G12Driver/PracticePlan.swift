import G12Core
import SwiftUI

/// Two items of the person's wheel to choose, from two groups if there are two. Actions that end or remove the drawing come last.
struct WheelPicks {
    struct Pick: Equatable { let group: Int, item: Int, action: Action }
    let first: Pick, second: Pick?
    init(_ s: WheelSetup) {
        let all = s.groups.indices.flatMap { g in s.groups[g].items.indices.map { Pick(group: g, item: $0, action: s.groups[g].items[$0]) } }
        func best(_ wanted: [InkCommand], not g: Int?) -> Pick? {
            let some = all.filter { $0.group != g }
            for c in wanted { if let p = some.first(where: { $0.action == .ink(c) }) { return p } }
            return some.first { $0.action != .drawOnScreen } ?? some.first
        }
        let good: [InkCommand] = [.green, .blue, .yellow, .extraThick, .thick, .thin, .marker, .circle, .box, .line, .pen, .freehand]
        first = best(good, not: nil)!
        second = best([.extraThick, .thick, .marker, .circle, .thin, .green, .blue], not: first.group)
    }
}

/// The exercises: where the targets are on the page, and what to do with them. Rules: docs/practice.md.
enum PracticePlan {
    static let size = CGSize(width: 600, height: 600)
    static let dots = [CGPoint(x: 120, y: 190), CGPoint(x: 300, y: 130), CGPoint(x: 480, y: 210)]
    static let box = CGRect(x: 180, y: 270, width: 240, height: 64)
    static let heading = (from: CGPoint(x: 90, y: 158), to: CGPoint(x: 430, y: 158))
    static let lineA = (from: CGPoint(x: 110, y: 200), to: CGPoint(x: 490, y: 200)), lineB = (from: CGPoint(x: 140, y: 470), to: CGPoint(x: 460, y: 330))
    static let title = CGRect(x: 120, y: 100, width: 230, height: 34), bar = CGRect(x: 316, y: 230, width: 52, height: 170), dot = CGPoint(x: 490, y: 500)

    @MainActor
    static func steps(_ lesson: String, _ b: ButtonFinder) -> (steps: [Lesson.Step], missing: String?) {
        func button(_ p: ButtonFinder.Place) -> Practice.Button { .init(p.slot, holds: p.holds && p.slot < 100) }
        /// Drawing lessons begin and end with the button, so the pen can click in the window again after them.
        func drawing(_ steps: [Lesson.Step]) -> (steps: [Lesson.Step], missing: String?) {
            guard let on = b.find(.drawOnScreen) else { return ([], "First give “Draw on Screen” to a button in Settings, Buttons.") }
            let off = b.whileDrawing(.drawOnScreen)
            return ([.init(.start(button(on)), "\(on.order) to start drawing.", voice: "\(on.spoken) to start drawing.")] + steps
                + [.init(.end(button(off)), "\(off.order) to end drawing.", voice: "Now end drawing with the button shown here.")], nil)
        }
        switch lesson {
        case "connect":
            return ([.init(.ready, "Connect the tablet, and allow both permissions."), .init(.hover, "Move the pen over the page at the right.")], nil)
        case "pen":
            return ([.init(.tap(dots), "Tap the three dots."),
                     .init(.pressure, "Draw one long line from thin to thick: press harder as you go."),
                     .init(.penButton, "Press a button on the pen.")], nil)
        case "buttons":
            let some = b.here.tabletButtons.indices.filter { stays(b.here.tabletButtons[$0]) }
            // Not the same place each time: spread over the tablet.
            let three = some.count <= 3 ? some : [some[0], some[some.count / 2], some[some.count - 1]]
            guard !three.isEmpty else { return ([], "First give actions to the tablet buttons in Settings, Buttons.") }
            return (three.map { .init(.press($0), "Press \(ButtonFinder.name($0)): \(b.here.tabletButtons[$0].title).", voice: "Press the button that lights up on the page.") }, nil)
        case "fine":
            guard let p = b.find(.fineArea) else { return ([], "First give “Fine Writing” to a button in Settings, Buttons.") }
            return ([.init(.fine(.init(p.slot, holds: p.holds && p.slot < 100)), "Hold \(p.name). A blue box shows where the pen writes.", voice: "Hold the button shown here. A blue box shows where the pen writes."),
                     .init(.write(box), "Keep it down, and write a word in the small box.")], nil)
        case "draw":
            let blue = b.whileDrawing(.ink(.blue)), undo = b.whileDrawing(.ink(.undo))
            return drawing([.init(.along(heading.from, heading.to), "Underline the title."),
                            .init(.color(.blue, button(blue)), "\(blue.order) to write in blue.", voice: "\(blue.spoken) to write in blue."),
                            .init(.undo(button(undo)), "\(undo.order) to take back the last line.", voice: "\(undo.spoken) to take back the last line.")])
        case "straight":
            let p = b.whileDrawing(.straightLine)
            return drawing([.init(.straight(lineA.from, lineA.to), "Hold \(p.name), and join the two upper dots.", voice: "Hold the button shown here, and join the two upper dots."),
                            .init(.straight(lineB.from, lineB.to), "Do the same with the two lower dots.")])
        case "wheel":
            let picks = WheelPicks(b.settings.wheel), w = Practice.Button(b.settings.wheel.button, holds: false), name = ButtonFinder.name(w.slot)
            // “Done” in the wheel ends drawing, so it is no exercise.
            var s = [picks.first, picks.second].compactMap { $0 }.filter { $0.action != .drawOnScreen }.enumerated().map { i, p in
                Lesson.Step(.choose(p.action, w), i == 0 ? "Hold \(name), move to \(WheelFace.name(p.action)), and release." : "Open the wheel again, and choose \(WheelFace.name(p.action)).",
                            voice: i == 0 ? "Open the wheel, and choose the item shown on the page." : "Open it again, and choose the next item.")
            }
            s.append(.init(.cancel(w), "Open the wheel, move to a group, go back to the center, and release."))
            return drawing(s)
        case "shapes":
            return drawing([.init(.shape(.circle, bar), "Draw a circle around the tall bar. Hold the pen still at the end."),
                            .init(.shape(.box, title), "Draw a box around the title. Hold still at the end."),
                            .init(.shape(.arrow, CGRect(x: dot.x - 10, y: dot.y - 10, width: 20, height: 20)), "Draw an arrow to the red dot, with its head last. Hold still at the end.")])
        default: return ([], nil)
        }
    }

    /// The action stays in this window. macOS itself takes some shortcuts, such as Screenshot, before any app gets them.
    static func stays(_ a: Action) -> Bool {
        switch a {
        case .none, .nextScreen, .drawOnScreen, .ink, .wheel: return false
        case let .key(code, flags, _, _):
            let f = NSEvent.ModifierFlags(rawValue: UInt(flags))
            let screenshot = f.contains([.command, .shift]) && [20, 21, 23, 22].contains(code)
            let switchesApp = f.contains(.command) && [48, 49, 50].contains(code) // Tab, Space, `
            let functionKey = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(code)
            return !screenshot && !switchesApp && !functionKey && !f.contains(.control)
        default: return true
        }
    }

    /// What to do after a wrong try. `goal` = the step that it belongs to.
    static func text(_ h: Practice.Hint, start: ButtonFinder.Place?) -> String {
        switch h {
        case .holdLonger: "The button came up too early. Hold it longer."
        case let .wrongButton(s): "That was \(ButtonFinder.name(s)). Look at the step again."
        case .missed: "Not in the right place yet. Follow the marks on the page."
        case .tooShort: "Make the line longer."
        case .startLighter: "Start with a lighter touch."
        case .pressHarder: "Good start. Press harder at the end."
        case .needsButton: "Keep the button down while you write."
        case .drawFirst: "There is no line to take back. Draw one first."
        case .startDrawing: "Drawing is off. \(start.map { "\($0.order) to start it again." } ?? "Start it again.")"
        case .nothingChosen: "You released before an item was marked. Move farther out."
        case let .otherItem(a): "That was \(WheelFace.name(a)). Open the wheel and try again."
        case .penLeft: "The pen went too far away. Keep it close to the tablet."
        case .goOutFirst: "First move to a group, then back to the center."
        case .goToCenter: "Go all the way back to the center before you release."
        case .holdStill: "Keep the tip down, and hold still at the end until the shape is clean."
        case let .otherShape(s): "That became \(s == .line ? "a line" : s == .arrow ? "an arrow" : s == .box ? "a box" : "a circle"). Try again."
        }
    }
}
