import XCTest
import G12Core

func shrink<T>(_ ops: [T], _ fails: ([T]) -> Bool) -> [T] {
    var ops = ops, size = max(1, ops.count / 2)
    while true {
        var i = 0, removed = false
        while i < ops.count {
            var t = ops; t.removeSubrange(i..<min(ops.count, i + size))
            if fails(t) { ops = t; removed = true } else { i += size }
        }
        if size == 1, !removed { return ops }
        size = max(1, size / 2)
    }
}

// MARK: Sheet against a simple model

enum SheetOp { case begin(CGPoint, Double), move(CGPoint, Double), end, perform(InkCommand), wait(Double), snap }

func segmentDistance(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Double {
    func cross(_ o: CGPoint, _ p: CGPoint, _ q: CGPoint) -> Double { (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x) }
    if cross(a, b, c) * cross(a, b, d) < 0, cross(c, d, a) * cross(c, d, b) < 0 { return 0 }
    func dist(_ p: CGPoint, _ s: CGPoint, _ e: CGPoint) -> Double {
        let l = (e.x - s.x) * (e.x - s.x) + (e.y - s.y) * (e.y - s.y)
        let t = l == 0 ? 0 : max(0, min(1, ((p.x - s.x) * (e.x - s.x) + (p.y - s.y) * (e.y - s.y)) / l))
        return hypot(p.x - s.x - t * (e.x - s.x), p.y - s.y - t * (e.y - s.y))
    }
    return min(dist(a, c, d), dist(b, c, d), dist(c, a, b), dist(d, a, b))
}

/// Whole lists as undo steps; fading ink is kept apart from them.
struct Model {
    struct Line { let n: Int; let tool: InkTool, color: InkColor, width: Double; var points: [InkPoint]; var ended: Double?; var shape: InkShape?
        /// With a shape, `points` are only the first point and the pen.
        var outline: [CGPoint] { shape.map { shapeOutline($0, points[0].at, points[points.count - 1].at) } ?? points.map(\.at) } }
    var ink: [Line] = [], fading: [Line] = [], undo: [[Line]] = [], redo: [[Line]] = []
    var shape: InkShape?, tool = InkTool.pen, color = InkColor.red, width = 0.0, time = 0.0, count = 0
    var open: InkTool?, before: [Line] = [], eraserAt = CGPoint.zero
    /// The eraser radius is not in the specification. False when a hit or a miss is not clear.
    var clear = true
    var visible: [Line] { (ink + fading).sorted { $0.n < $1.n } }

    mutating func touch(_ p: CGPoint) {
        func hit(_ l: Line) -> Bool {
            var d = Double.infinity
            let o = l.outline
            for i in o.indices { d = min(d, segmentDistance(eraserAt, p, o[max(0, i - 1)], o[i])) }
            // The size of an arrow head is not in the specification.
            if l.shape == .arrow, d > 0.5, segmentDistance(eraserAt, p, o[o.count - 1], o[o.count - 1]) < 90 { clear = false }
            if d > 0.5, d < 40 { clear = false }
            return d <= 0.5
        }
        ink.removeAll(where: hit); fading.removeAll(where: hit); eraserAt = p
    }
    mutating func step(_ old: [Line]) { undo.append(old); redo = [] }
    mutating func end() {
        guard let o = open else { return }
        open = nil
        if o == .fading { fading[fading.count - 1].ended = time; return }
        if o != .eraser { ink[ink.count - 1].ended = time }
        if ink.count != before.count { step(before) }
    }
    mutating func apply(_ op: SheetOp) {
        switch op {
        case let .begin(p, pr):
            end(); open = tool; before = ink; count += 1
            let l = Line(n: count, tool: tool, color: color, width: width, points: [InkPoint(at: p, pressure: pr)], shape: shape)
            if tool == .eraser { eraserAt = p; touch(p) } else if tool == .fading { fading.append(l) } else { ink.append(l) }
        case let .move(p, pr):
            guard let o = open else { return }
            if o == .eraser { touch(p); return }
            func extend(_ l: inout Line) {
                if let h = l.shape { l.points = [l.points[0], InkPoint(at: p, pressure: pr)]; if nearlyRound(h, l.points[0].at, p) { clear = false } } else { l.points.append(InkPoint(at: p, pressure: pr)) }
            }
            if o == .fading { extend(&fading[fading.count - 1]) } else { extend(&ink[ink.count - 1]) }
        case .end: end()
        case .snap: if let o = open, o != .eraser, shape == nil { clear = false }     // see ShapeTests
        case let .wait(s): time += s; fading.removeAll { $0.ended.map { time - $0 >= InkSheet.fadeTime } ?? false }
        case let .perform(c):
            end()
            switch c {
            case .undo: if let l = undo.popLast() { redo.append(ink); ink = l }
            case .redo: if let l = redo.popLast() { undo.append(ink); ink = l }
            case .pen: tool = .pen; shape = nil
            case .eraser: tool = .eraser
            case .marker: tool = .marker; shape = nil
            case .fading: tool = .fading; shape = nil
            case .red, .blue, .green, .yellow, .black, .white:
                color = [.red: .red, .blue: .blue, .green: .green, .yellow: .yellow, .black: .black, .white: .white][c]!; if tool == .eraser { tool = .pen }
            case .freehand, .line, .arrow, .box, .circle: shape = [.line: .line, .arrow: .arrow, .box: .box, .circle: .circle][c]; if tool == .eraser { tool = .pen }
            case .thinner, .thicker, .thin, .medium, .thick, .extraThick: break
            case .clear: if !ink.isEmpty { step(ink) }; ink = []; fading = []
            }
        }
    }
}

final class RandomInkTests: XCTestCase {
    static func run(_ ops: [SheetOp]) -> String? {
        var s = InkSheet(), m = Model(); m.width = s.width
        for (i, op) in ops.enumerated() {
            m.apply(op); if !m.clear { return nil }
            switch op {
            case let .begin(p, pr): s.begin(at: p, pressure: pr, time: m.time)
            case let .move(p, pr): s.move(to: p, pressure: pr)
            case .end: s.end(time: m.time)
            case .snap: let old = s.strokes; if s.snap() || s.strokes != old { return "\(i): snap() changed something" }
            case let .wait(t): _ = t; s.tick(time: m.time)
            case let .perform(c):
                let w = s.width; s.perform(c, time: m.time); m.width = s.width
                if !InkSheet.widths.contains(s.width) || (![.thinner, .thicker, .thin, .medium, .thick, .extraThick].contains(c) && w != s.width) { return "\(i): width \(s.width) after \(c)" }
            }
            let v = m.visible
            if s.tool != m.tool || s.color != m.color || s.shape != m.shape { return "\(i): tool \(s.tool) \(s.color) \(String(describing: s.shape)), expected \(m.tool) \(m.color) \(String(describing: m.shape))" }
            if s.strokes.count != v.count { return "\(i): \(s.strokes.count) strokes, expected \(v.count)" }
            for (a, b) in zip(s.strokes, v) {
                if a.tool != b.tool || a.color != b.color || a.width != b.width || (b.shape == nil && a.points != b.points) || a.endedAt != b.ended { return "\(i): stroke \(a), expected \(b)" }
                if let h = b.shape, let e = shapeError(a, h, b.points[0].at, b.points[b.points.count - 1].at) { return "\(i): \(h): \(e)" }
                let o = s.opacity(of: a, time: m.time)
                if o < 0 || o > 1 || ((a.tool != .fading || a.endedAt == nil) && o != 1) { return "\(i): opacity \(o) of \(a)" }
            }
        }
        return nil
    }
    func testI1to9_randomAgainstAModel() { searchSheet(circles: true) }
    /// Without the cause of testI19_circleWithTwoMoves, so that it does not hide others.
    func testI1to9_randomWithoutCircles() { searchSheet(circles: false) }
    private func searchSheet(circles: Bool) {
        var steps = 0, erased = 0
        for seed in 1...4000 as ClosedRange<UInt64> {
            var g = Gen(seed: seed), ops: [SheetOp] = [], m = Model()
            func point() -> CGPoint { P(Double(g.int(10)) * 50, Double(g.int(8)) * 50) }
            for _ in 0..<80 {
                for _ in 0..<12 {     // an unclear eraser movement is chosen again
                    let op: SheetOp
                    switch g.int(20) {
                    case 0..<5: op = .begin(point(), Double(g.int(11)) / 10)
                    case 5..<10: op = .move(point(), Double(g.int(11)) / 10)
                    case 10..<13: op = .end
                    case 13: op = g.int(3) == 0 ? .snap : .wait([0.1, 0.8, 1.6][g.int(3)])
                    case 14: op = .perform(.undo)
                    case 15: op = .perform(.redo)
                    case 16: op = .perform([.eraser, .eraser, .fading, .pen][g.int(4)])
                    default: op = .perform(InkCommand.allCases[g.int(InkCommand.allCases.count)])
                    }
                    if !circles, case .perform(.circle) = op { continue }
                    var t = m; t.apply(op)
                    if t.clear { if t.open == .eraser, t.ink.count < m.ink.count { erased += 1 }; m = t; ops.append(op); break }
                }
            }
            steps += ops.count
            if let e = Self.run(ops) {
                let small = shrink(ops) { Self.run($0) != nil }
                return XCTFail("seed \(seed): \(e)\nshort: \(Self.run(small) ?? "")\n\(small.map { "\($0)" }.joined(separator: "\n"))")
            }
        }
        print("sheet steps \(steps), eraser hits \(erased)"); XCTAssertGreaterThan(erased, 1000)
    }

    // MARK: Engine

    enum Op { case pen(Int, Int, Int), button(Int), penButton(Int), wait(Double), stay(Double), reset, stop, settings(UInt64), screen(Bool), identifying(Bool), disconnect, choose(Int, Int) }

    static func settings(_ seed: UInt64) -> Settings {
        var g = Gen(seed: seed), s = Settings()
        let pool = everyAppAction + [D, D, D, K(41), .straightLine, .fineArea, .holdToScroll]
        s.profiles = []
        s.tabletButtons = (0..<12).map { _ in pool[g.int(pool.count)] }; s.holdButtons = (0..<12).map { _ in g.int(2) == 0 ? .none : pool[g.int(pool.count)] }
        s.penButtons = [pool[g.int(pool.count)], pool[g.int(pool.count)]]
        s.rotation = g.int(4) * 90; s.keepProportions = g.int(2) == 0; s.smoothing = [0, 0.15, 1][g.int(3)]; s.tapSteadiness = [0, 2, 5][g.int(3)]
        return s
    }
    static func ops(_ seed: UInt64, liftBeforeReset: Bool) -> [Op] {
        var g = Gen(seed: seed), out: [Op] = [.settings(g.next()), .pen(2000, 2000, hover)], x = 2000, y = 2000, touching = false
        let used = [1, 2, 9, 11, 0]
        for _ in 0..<(10 + g.int(70)) {
            switch g.int(20) {
            case 0..<8:
                if g.int(4) == 0 { touching.toggle() }
                for _ in 0..<(1 + g.int(6)) {
                    x = min(4096, max(0, x + g.int(400) - 200)); y = min(4096, max(0, y + g.int(400) - 200))
                    out.append(.pen(x, y, touching ? 800 + g.int(640) : 1475 + g.int(120)))
                }
            case 8..<13: out.append(.button(used[g.int(5)]))
            case 13:
                if g.int(2) == 0 { out.append(.penButton(g.int(3))) }
                else {      // a choice on the wheel, from about here
                    x = 1500 + g.int(1000); y = 1500 + g.int(1000)
                    out += [.pen(x, y, touching ? 1000 : hover), .penButton(2), .choose(g.int(5), g.int(40))]
                    if g.int(5) > 0 { out += [.stay(0.05), .penButton(0), .stay(0.05)] }
                }
            case 14: out.append(.wait([0.05, 0.11, 0.35][g.int(3)]))
            case 15: out.append(.stay([0.05, 0.28, 0.35][g.int(3)]))
            case 16:
                if g.int(3) > 0 { out.append(g.int(2) == 0 ? .stop : .disconnect); continue }
                if liftBeforeReset { touching = false; x = x < 2000 ? x + 1 : x - 1; out.append(.pen(x, y, hover)) }
                out.append(.reset)
            case 17: out.append(.settings(g.next()))
            case 18: out.append(.screen(g.int(2) == 0))
            default: out.append(.identifying(g.int(4) == 0))
            }
        }
        return out
    }
    static var switches = 0, inked = 0, opened = 0
    static func run(_ ops: [Op], log: ((String) -> Void)? = nil) -> String? {
        let r = Rig(); r.settles = false; var c = Checker(), screen = screenA, blocked = false, mark = 0, sheet = 0, on = false, tipDown = false, lastPen = -1.0, near = false, sent: [Int]?
        func remap() { r.engine.mapping = Mapping(settings: r.settings, screen: screen) }
        r.rec.onNext = { screen = screen == screenA ? screenB : screenA; remap() }
        /// Follows rules 3 and 8 for one report at `t`. True when a new touch begins.
        func pen(_ x: Int, _ y: Int, _ raw: Int, _ button: Int, at t: Double) -> Bool {
            if t - lastPen > 0.1 { near = false; tipDown = false; blocked = false }
            let data = [x, y, raw, button]
            if !near, data == sent { return false }       // the pen is gone and nothing is different: not pen data
            let touch = raw < 1450 && !tipDown
            sent = data; near = true; lastPen = t; tipDown = raw < 1450 || (tipDown && raw <= 1470)
            if raw > 1470 { blocked = false }
            return touch
        }
        for op in ops + [.pen(1000, 1000, hover), .wait(0.4), .reset] {
            let firstSheet = r.sheets.count, firstWheel = r.wheels.count, wheelWasOpen = r.wheel != nil, n = r.events.count, wasOn = r.engine.drawing, wasBlocked = blocked, before = r.strokes.count
            var newTouch = false
            switch op {
            case let .pen(x, y, raw):
r.report(x, y, raw: raw); newTouch = pen(x, y, raw, r.pen, at: r.t)
            case let .button(s): if r.slots.contains(s) { r.up(s) } else { r.down(s) }
            case let .penButton(p): r.pen = p; r.report(); newTouch = pen(r.x, r.y, r.raw, p, at: r.t)
            case let .wait(s): r.quiet(s)
            case let .stay(s): 
                let end = r.t + s
                while r.t + 0.006 <= end + 1e-9 { r.report(); if pen(r.x, r.y, r.raw, r.pen, at: r.t) { newTouch = true } }
            case .reset: 
                if r.t - lastPen > 0.1 { near = false; tipDown = false; blocked = false }
                r.engine.reset(); near = false; blocked = tipDown
                if r.engine.drawing || r.engine.inRange || r.guide != Guide() { return "I15 reset" }
            case .disconnect:
                if r.t - lastPen > 0.1 { near = false; tipDown = false; blocked = false }
                let old = (r.ink.tool, r.ink.color, r.ink.width, r.ink.shape)
                let line = r.guide.from != nil ? 1 : 0      // an open straight line comes to the sheet when it ends
                r.engine.disconnect(); near = false; blocked = tipDown
                if r.engine.drawing != wasOn { return "I15 disconnect changed drawing" }
                if r.engine.inRange || r.guide != Guide() || r.wheel != nil || r.pressed.last ?? [] != [] { return "I15 disconnect leaves something" }
                if wasOn, r.strokes.count != before + line || old != (r.ink.tool, r.ink.color, r.ink.width, r.ink.shape) { return "I15 disconnect changed the sheet" }
                if r.strokes.contains(where: { $0.endedAt == nil }) { return "I15 an open stroke after disconnect" }
            case let .choose(group, item):
                newTouch = r.choose(group, item) { pen(r.x, r.y, r.raw, r.pen, at: r.t) }
            case .stop: r.engine.stopDrawing(); if r.engine.drawing { return "I15 stopDrawing" }
            case let .settings(s): r.settings = settings(s); r.engine.settings = r.settings; remap(); if r.engine.drawing != wasOn { return "I12 settings changed drawing" }
            case let .screen(b): let old = screen; screen = b ? screenB : screenA; remap(); if old != screen, r.wheel != nil { return "I28 the wheel is open on a new screen" }
            case let .identifying(b): r.engine.identifying = b
            }
            log?("\(op)  drawing \(r.engine.drawing), strokes \(r.strokes.count)"); for e in r.events[n...] { log?("      \(e)") }
            if let e = c.feed(r.events, screens: [screenA, screenB]) { return e }
            if r.engine.inRange != c.near { return "R2 inRange" }
            switch op { case .reset, .disconnect: if let e = c.stuck { return e }; default: break }
            // The wheel
            if r.wheel != nil, !r.engine.drawing || !r.engine.inRange { return "I28 the wheel is open, drawing \(r.engine.drawing), pen near \(r.engine.inRange)" }
            if r.wheel != nil, r.strokes.contains(where: { $0.endedAt == nil }) { return "I22 an open stroke while the wheel is open" }
            if r.wheels[firstWheel...].contains(where: { $0 != nil }) { opened += 1 }
            if wheelWasOpen || r.wheels.count > firstWheel, !newTouch { blocked = tipDown }
            // Rule 10
            let changed = mark < r.marks.count
            while mark < r.marks.count { if r.marks[mark].1 == on { return "I10 onDrawing(\(on)) twice" }; on = r.marks[mark].1; mark += 1; switches += 1 }
            if on != r.engine.drawing { return "I10 drawing \(r.engine.drawing), onDrawing said \(on)" }
            // Rule 11
            if wasOn, on, !changed, let e = r.events[n...].first(where: { !allowed($0) }) { return "I11 the app got \(e)" }
            // Rule 13
            if changed, on, let e = c.stuck { return "I13 \(e)" }
            if wasBlocked, blocked, !changed {
                if r.sheets[firstSheet...].contains(where: { $0.0.strokes.contains { $0.endedAt == nil } }) { return "I13 a new stroke before the tip lifts" }
                if let e = r.events[n...].first(where: { if case .button(.left, true, _, _, _) = $0 { true } else { false } }) { return "I13 \(e) before the tip lifts" }
            }
            if changed { blocked = tipDown && !newTouch }
            // The sheet
            if (changed && !newTouch) || !on, r.strokes.contains(where: { $0.endedAt == nil }) { return "I13 an open stroke when drawing changed" }
            for (s, _) in r.sheets[sheet...] { for p in s.strokes.last?.points.suffix(s.shape == nil ? 2 : 60) ?? [] where !(0...1).contains(p.pressure) || ![screenA, screenB].contains(where: { $0.insetBy(dx: -0.001, dy: -0.001).contains(p.at) }) { return "R4 on the sheet: \(p)" } }
            sheet = r.sheets.count; if on, r.strokes.count > before { inked += 1 }
        }
        if let e = r.idleTick { return "R27 \(e)" }
        return c.stuck
    }
    func testI10to16_randomEngine() { search(liftBeforeReset: false) }
    /// Avoids the cause of testR3_twoResetsWithTheTipDown and testI15_drawingStartsAgainWithTheTipStillDown, so that it
    /// does not hide other failures.
    func testI10to16_randomEngineWithoutTouchAtReset() { search(liftBeforeReset: true) }
    private func search(liftBeforeReset: Bool) {
        var found: [String: Int] = [:]
        for seed in 1...5000 as ClosedRange<UInt64> {
            let ops = Self.ops(seed, liftBeforeReset: liftBeforeReset); guard let e = Self.run(ops) else { continue }
            let kind = String(e.prefix(9)); found[kind, default: 0] += 1; if found[kind]! > 1 { continue }
            let small = shrink(ops) { Self.run($0)?.hasPrefix(kind) == true }
            var log = ""; let why = Self.run(small) { log += $0 + "\n" }
            let used = small.compactMap { if case let .settings(s) = $0 { Self.settings(s) } else { nil } }.map { s in [1, 2, 9, 11, 0].map { "\($0): \(s.tabletButtons[$0].title)/\(s.holdButtons[$0].title)" }.joined(separator: ", ") + " pen \(s.penButtons.map(\.title))" }
            XCTFail("seed \(seed): \(why ?? e)\n\(log)\(used)")
        }
        print("engine failures by kind", found, "switches", Self.switches, "strokes", Self.inked, "wheel steps", Self.opened)
        XCTAssertGreaterThan(Self.switches, 1000); XCTAssertGreaterThan(Self.inked, 1000)
    }
}

extension Rig {
    /// Items from 20: first another group opens, then the pen changes the group in the first ring (rule 24).
    /// Moves out to a group and to one of its items, a report each 6 ms. `each` is called after each report.
    func choose(_ group: Int, _ item: Int, each: () -> Bool = { false }) -> Bool {
        guard let w = wheel else { return false }
        let m = engine.mapping, k = item % 20 % Wheel.groups[group].items.count
        var touched = false
        // The tablet point that is nearest to a screen point, found from three points of the (linear) mapping.
        func go(_ angle: Double, _ distance: Double) {
            let a = angle * .pi / 180, q = CGPoint(x: w.center.x + distance * sin(a), y: w.center.y - distance * cos(a))
            let o = m.point(x: 2048, y: 2048), ex = m.point(x: 2348, y: 2048), ey = m.point(x: 2048, y: 2348)
            let ax = (ex.x - o.x) / 300, ay = (ex.y - o.y) / 300, bx = (ey.x - o.x) / 300, by = (ey.y - o.y) / 300, det = ax * by - ay * bx
            let dx = q.x - o.x, dy = q.y - o.y
            report(min(4096, max(0, 2048 + Int(((dx * by - dy * bx) / det).rounded()))), min(4096, max(0, 2048 + Int(((dy * ax - dx * ay) / det).rounded()))))
            if each() { touched = true }
        }
        go(Wheel.angle(group: group), 5)
        if item >= 20 {
            for _ in 0..<45 { go(Wheel.angle(group: (group + 1 + item % 4) % Wheel.groups.count), 50) }
            for _ in 0..<(item % 2 == 0 ? 20 : 12) { go(Wheel.angle(group: group), 50) }
        }
        go(Wheel.angle(group: group), 50); go(Wheel.angle(group: group), 95); go(Wheel.angle(group: group, item: k), 110)
        return touched
    }
}
