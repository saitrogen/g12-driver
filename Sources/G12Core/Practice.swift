import CoreGraphics

/// Sees in the driver's events that the person did each step of an exercise, and what went wrong if not. Rules: docs/practice.md.
public struct Practice {
    public struct Button: Equatable {
        /// 0-11 = tablet, 101 and 102 = pen.
        public let slot: Int, holds: Bool
        public init(_ slot: Int, holds: Bool) { self.slot = slot; self.holds = holds }
    }
    public enum Shape: Equatable { case line, arrow, box, circle }
    /// Places are points on the page.
    public enum Goal: Equatable {
        case ready, hover
        case tap([CGPoint]), pressure, penButton, press(Int)
        case fine(Button), write(CGRect)
        case start(Button), end(Button)
        case along(CGPoint, CGPoint), color(InkColor, Button), undo(Button)
        case straight(CGPoint, CGPoint)
        case choose(Action, Button), cancel(Button)
        case shape(Shape, CGRect)

        public var needsDrawing: Bool {
            switch self {
            case .along, .color, .undo, .straight, .choose, .cancel, .shape: true
            default: false
            }
        }
        /// The button that this step asks for, if other tablet buttons are a mistake.
        var button: Button? {
            switch self {
            case let .press(s): Button(s, holds: false)
            case let .fine(b), let .start(b), let .end(b), let .color(_, b), let .undo(b): b
            default: nil
            }
        }
    }
    public enum Phase { case hover, down, move, up }
    /// Places are points on the screen.
    public enum Event {
        case ready
        case pen(Phase, CGPoint, pressure: Double)
        case pressed(Set<Int>), guide(Guide), drawing(Bool), ink(InkSheet), wheel(Wheel?)
    }
    public enum Hint: Equatable {
        case holdLonger, wrongButton(Int), missed, tooShort, startLighter, pressHarder, needsButton, drawFirst
        case startDrawing, nothingChosen, otherItem(Action), penLeft, goOutFirst, goToCenter, holdStill, otherShape(Shape)
    }
    static let near = 26.0, tipNear = 45.0

    public let goals: [Goal]
    /// Top left of the page on the screen.
    public var origin = CGPoint.zero
    public private(set) var done = 0
    public private(set) var hits: Set<Int> = []
    public private(set) var hint: Hint?
    public var goal: Goal? { goals.indices.contains(done) ? goals[done] : nil }

    // What the driver does now.
    private var isReady = false, drawing = false, fine = false
    private var pressed: Set<Int> = [], since: [Int: Double] = [:]
    /// The open stroke on the page.
    private var stroke: [(at: CGPoint, pressure: Double)] = [], strokeWasFine = false, inBox = 0.0, inBoxNow = 0.0
    /// The sheet, and how its open stroke is made.
    private var sheet = InkSheet(), viaGuide = false, snapped = false
    /// `wentOut` = the pen was on a group in this opening of the wheel.
    private var wheel: Wheel?, wentOut = false

    public init(_ goals: [Goal]) { self.goals = goals; settle() }

    public mutating func saw(_ e: Event, at t: Double) {
        guard let goal else { return }
        switch e {
        case .ready: isReady = true
        case let .pen(phase, p, pressure): pen(phase, CGPoint(x: p.x - origin.x, y: p.y - origin.y), pressure, goal)
        case let .pressed(now): press(now, t, goal)
        case let .guide(g):
            fine = g.area != nil
            if g.from != nil { viaGuide = true }
            if fine, case .fine = goal { tick() }
        case let .drawing(on):
            drawing = on; sheet = InkSheet(); viaGuide = false; snapped = false; wheel = nil
            if goal.needsDrawing { hint = on ? (hint == .startDrawing ? nil : hint) : .startDrawing }
        case let .ink(s): ink(s, goal)
        case let .wheel(w): turn(w, goal)
        }
        settle()
    }

    private mutating func tick() { done += 1; hint = nil; hits = []; inBox = 0; wentOut = false }

    /// Steps that are already true need no action.
    private mutating func settle() {
        while let goal {
            let isTrue = switch goal {
            case .ready: isReady
            case .start: drawing
            case .end: !drawing
            case let .color(c, _): drawing && sheet.color == c
            default: false
            }
            guard isTrue else { return }
            tick()
        }
    }

    // MARK: Buttons

    private mutating func press(_ now: Set<Int>, _ t: Double, _ goal: Goal) {
        let down = now.subtracting(pressed), up = pressed.subtracting(now)
        pressed = now
        for s in down { since[s] = t }
        if case let .press(slot) = goal, down.contains(slot) { return tick() }
        if case .penButton = goal, down.contains(where: { $0 > 100 }) { return tick() }
        // With drawing off, the person must first start it again, with another button.
        guard let b = goal.button, drawing || !goal.needsDrawing else { return }
        if let other = down.filter({ $0 < 100 && $0 != b.slot }).min() { hint = .wrongButton(other) }
        switch goal {
        case .undo where down.contains(b.slot) && sheet.strokes.isEmpty: hint = .drawFirst
        // When a goal is reached, the driver says so before the button comes up.
        case .fine, .start: if b.holds, up.contains(b.slot), t - (since[b.slot] ?? t) < Engine.holdTime { hint = .holdLonger }
        default: break
        }
    }

    // MARK: The page

    private mutating func pen(_ phase: Phase, _ p: CGPoint, _ pressure: Double, _ goal: Goal) {
        if goal == .hover { return tick() }
        switch phase {
        case .hover: return
        case .down: stroke = [(p, pressure)]; strokeWasFine = fine; inBoxNow = 0
        case .move, .up:
            guard let last = stroke.last else { return }
            if case let .write(box) = goal, fine, box.contains(p), box.contains(last.at) { inBoxNow += Self.way(last.at, p) }
            // The end of a stroke has no pressure of its own.
            if phase == .move { stroke.append((p, pressure)) }
        }
        if phase == .down, goal.needsDrawing, !drawing { hint = .startDrawing }
        guard phase == .up, let first = stroke.first else { return }
        defer { stroke = [] }
        switch goal {
        case let .tap(dots):
            let open = dots.indices.filter { !hits.contains($0) && Self.way(dots[$0], first.at) <= Self.near }
            guard let i = open.min(by: { Self.way(dots[$0], first.at) < Self.way(dots[$1], first.at) }) else { hint = .missed; return }
            hits.insert(i); hint = nil
            if hits.count == dots.count { tick() }
        case .pressure:
            let all = stroke.map(\.pressure), start = all.prefix(max(all.count / 4, 1))
            let length = zip(stroke, stroke.dropFirst()).reduce(0) { $0 + Self.way($1.0.at, $1.1.at) } + Self.way(stroke.last!.at, p)
            if length < 150 { hint = .tooShort }
            else if start.reduce(0, +) / Double(start.count) > 0.35 { hint = .startLighter }
            else if all.max()! < 0.6 { hint = .pressHarder }
            else { tick() }
        case .write:
            inBox += inBoxNow
            if inBox >= 100 { tick() } else if inBoxNow > 0 { hint = nil } else { hint = strokeWasFine ? .missed : .needsButton }
        default: break
        }
    }

    // MARK: The clean sheet

    private mutating func ink(_ new: InkSheet, _ goal: Goal) {
        let old = sheet
        sheet = new
        guard let s = new.strokes.last else { if case .undo = goal, !old.strokes.isEmpty, new.tool != .eraser { tick() }; return }
        if case .undo = goal, new.strokes.count < old.strokes.count, new.tool != .eraser { return tick() }
        let before = old.strokes.last, isSame = new.strokes.count == old.strokes.count && before?.endedAt == nil
        if !isSame, new.strokes.count <= old.strokes.count { return }
        // Only a clean shape makes an open freehand stroke shorter.
        if !isSame { snapped = false } else if s.endedAt == nil, new.shape == nil, let b = before, s.points.count < b.points.count { snapped = true }
        guard s.endedAt != nil else { return }
        let straight = viaGuide
        viaGuide = false
        let points = s.points.map { CGPoint(x: $0.at.x - origin.x, y: $0.at.y - origin.y) }
        guard let first = points.first, let last = points.last else { return }
        switch goal {
        case let .along(a, b): if Self.follows(points, a, b) { tick() } else { hint = .missed }
        case let .straight(a, b):
            func joins(_ a: CGPoint, _ b: CGPoint) -> Bool { Self.way(first, a) <= Self.near && Self.way(last, b) <= Self.near }
            if !straight { hint = .needsButton } else if joins(a, b) || joins(b, a) { tick() } else { hint = .missed }
        case let .shape(want, target):
            guard snapped, !straight else { hint = .holdStill; return }
            let kind: Shape = points.count == 2 ? .line : first != last ? .arrow : points.count == 5 ? .box : .circle
            if kind != want { hint = .otherShape(kind) } else if Self.fits(points, kind, target) { tick() } else { hint = .missed }
        default: break
        }
    }

    private static func follows(_ p: [CGPoint], _ a: CGPoint, _ b: CGPoint) -> Bool {
        let l = max(way(a, b), 1), u = CGVector(dx: (b.x - a.x) / l, dy: (b.y - a.y) / l)
        let along = p.map { min(max(($0.x - a.x) * u.dx + ($0.y - a.y) * u.dy, 0), l) }
        let off = zip(p, along).map { way($0, CGPoint(x: a.x + u.dx * $1, y: a.y + u.dy * $1)) }
        return along.max()! - along.min()! >= 0.7 * l && off.reduce(0, +) / Double(off.count) <= 25
    }
    private static func fits(_ p: [CGPoint], _ kind: Shape, _ target: CGRect) -> Bool {
        let middle = CGPoint(x: target.midX, y: target.midY)
        if kind == .line { return true }
        if kind == .arrow { return way(p[1], middle) <= tipNear }
        let x = p.map(\.x), y = p.map(\.y), box = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
        let common = box.intersection(target)
        return !common.isNull && common.width >= 0.8 * target.width && common.height >= 0.8 * target.height && target.contains(CGPoint(x: box.midX, y: box.midY))
    }
    private static func way(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    // MARK: The wheel

    private mutating func turn(_ new: Wheel?, _ goal: Goal) {
        if let new { if wheel == nil { wentOut = false }; wheel = new; if new.group != nil { wentOut = true }; return }
        guard let last = wheel else { return }
        wheel = nil
        switch goal {
        case let .choose(want, b):
            // The driver tells the release of the button first. If it is still down, the pen went away and nothing was chosen.
            if pressed.contains(b.slot) { hint = .penLeft } else if last.action == want { tick() } else { hint = last.action.map(Hint.otherItem) ?? .nothingChosen }
        case let .cancel(b):
            if pressed.contains(b.slot) { hint = .penLeft } else if let a = last.action { hint = .otherItem(a) }
            else if last.group != nil { hint = .goToCenter } else if wentOut { tick() } else { hint = .goOutFirst }
        default: break
        }
    }
}
