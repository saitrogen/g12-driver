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

enum SheetOp { case begin(CGPoint, Double), move(CGPoint, Double), end, perform(InkCommand), wait(Double) }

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
    struct Line { let n: Int; let tool: InkTool, color: InkColor, width: Double; var points: [InkPoint]; var ended: Double? }
    var ink: [Line] = [], fading: [Line] = [], undo: [[Line]] = [], redo: [[Line]] = []
    var tool = InkTool.pen, color = InkColor.red, width = 0.0, time = 0.0, count = 0
    var open: InkTool?, before: [Line] = [], eraserAt = CGPoint.zero
    /// The eraser radius is not in the specification. False when a hit or a miss is not clear.
    var clear = true
    var visible: [Line] { (ink + fading).sorted { $0.n < $1.n } }

    mutating func touch(_ p: CGPoint) {
        func hit(_ l: Line) -> Bool {
            var d = Double.infinity
            for i in l.points.indices { d = min(d, segmentDistance(eraserAt, p, l.points[max(0, i - 1)].at, l.points[i].at)) }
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
            let l = Line(n: count, tool: tool, color: color, width: width, points: [InkPoint(at: p, pressure: pr)])
            if tool == .eraser { eraserAt = p; touch(p) } else if tool == .fading { fading.append(l) } else { ink.append(l) }
        case let .move(p, pr):
            guard let o = open else { return }
            if o == .eraser { touch(p) } else if o == .fading { fading[fading.count - 1].points.append(InkPoint(at: p, pressure: pr)) } else { ink[ink.count - 1].points.append(InkPoint(at: p, pressure: pr)) }
        case .end: end()
        case let .wait(s): time += s; fading.removeAll { $0.ended.map { time - $0 >= InkSheet.fadeTime } ?? false }
        case let .perform(c):
            end()
            switch c {
            case .undo: if let l = undo.popLast() { redo.append(ink); ink = l }
            case .redo: if let l = redo.popLast() { undo.append(ink); ink = l }
            case .pen: tool = .pen
            case .eraser: tool = .eraser
            case .marker: tool = .marker
            case .fading: tool = .fading
            case .red: color = .red; if tool == .eraser { tool = .pen }
            case .blue: color = .blue; if tool == .eraser { tool = .pen }
            case .thinner, .thicker: break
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
            case let .wait(t): _ = t; s.tick(time: m.time)
            case let .perform(c):
                let w = s.width; s.perform(c, time: m.time); m.width = s.width
                if !InkSheet.widths.contains(s.width) || (c != .thinner && c != .thicker && w != s.width) { return "\(i): width \(s.width) after \(c)" }
            }
            let v = m.visible
            if s.tool != m.tool || s.color != m.color { return "\(i): tool \(s.tool) \(s.color), expected \(m.tool) \(m.color)" }
            if s.strokes.count != v.count { return "\(i): \(s.strokes.count) strokes, expected \(v.count)" }
            for (a, b) in zip(s.strokes, v) {
                if a.tool != b.tool || a.color != b.color || a.width != b.width || a.points != b.points || a.endedAt != b.ended { return "\(i): stroke \(a), expected \(b)" }
                let o = s.opacity(of: a, time: m.time)
                if o < 0 || o > 1 || ((a.tool != .fading || a.endedAt == nil) && o != 1) { return "\(i): opacity \(o) of \(a)" }
            }
        }
        return nil
    }
    func testI1to9_randomAgainstAModel() {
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
                    case 13: op = .wait([0.1, 0.8, 1.6][g.int(3)])
                    case 14: op = .perform(.undo)
                    case 15: op = .perform(.redo)
                    case 16: op = .perform([.eraser, .eraser, .fading, .pen][g.int(4)])
                    default: op = .perform(InkCommand.allCases[g.int(InkCommand.allCases.count)])
                    }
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

    enum Op { case pen(Int, Int, Int), button(Int), penButton(Int), wait(Double), stay(Double), reset, stop, settings(UInt64), screen(Bool), identifying(Bool) }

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
            case 13: out.append(.penButton(g.int(3)))
            case 14: out.append(.wait([0.05, 0.11, 0.35][g.int(3)]))
            case 15: out.append(.stay([0.05, 0.28, 0.35][g.int(3)]))
            case 16:
                if g.int(3) > 0 { out.append(.stop); continue }
                if liftBeforeReset { touching = false; x = x < 2000 ? x + 1 : x - 1; out.append(.pen(x, y, hover)) }
                out.append(.reset)
            case 17: out.append(.settings(g.next()))
            case 18: out.append(.screen(g.int(2) == 0))
            default: out.append(.identifying(g.int(4) == 0))
            }
        }
        return out
    }
    static var switches = 0, inked = 0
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
            let n = r.events.count, wasOn = r.engine.drawing, wasBlocked = blocked, before = r.strokes.count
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
            case .stop: r.engine.stopDrawing(); if r.engine.drawing { return "I15 stopDrawing" }
            case let .settings(s): r.settings = settings(s); r.engine.settings = r.settings; remap(); if r.engine.drawing != wasOn { return "I12 settings changed drawing" }
            case let .screen(b): screen = b ? screenB : screenA; remap()
            case let .identifying(b): r.engine.identifying = b
            }
            log?("\(op)  drawing \(r.engine.drawing), strokes \(r.strokes.count)"); for e in r.events[n...] { log?("      \(e)") }
            if let e = c.feed(r.events, screens: [screenA, screenB]) { return e }
            if r.engine.inRange != c.near { return "R2 inRange" }
            if case .reset = op, let e = c.stuck { return e }
            // Rule 10
            let changed = mark < r.marks.count
            while mark < r.marks.count { if r.marks[mark].1 == on { return "I10 onDrawing(\(on)) twice" }; on = r.marks[mark].1; mark += 1; switches += 1 }
            if on != r.engine.drawing { return "I10 drawing \(r.engine.drawing), onDrawing said \(on)" }
            // Rule 11
            if wasOn, on, !changed, let e = r.events[n...].first(where: { !allowed($0) }) { return "I11 the app got \(e)" }
            // Rule 13
            if changed, on, let e = c.stuck { return "I13 \(e)" }
            if wasBlocked, blocked, !changed {
                if r.strokes.count > before { return "I13 a new stroke before the tip lifts" }
                if let e = r.events[n...].first(where: { if case .button(.left, true, _, _, _) = $0 { true } else { false } }) { return "I13 \(e) before the tip lifts" }
            }
            if changed { blocked = tipDown && !newTouch }
            // The sheet
            if (changed && !newTouch) || !on, r.strokes.contains(where: { $0.endedAt == nil }) { return "I13 an open stroke when drawing changed" }
            for (s, _) in r.sheets[sheet...] { for p in s.strokes.last?.points.suffix(2) ?? [] where !(0...1).contains(p.pressure) || ![screenA, screenB].contains(where: { $0.insetBy(dx: -0.001, dy: -0.001).contains(p.at) }) { return "R4 on the sheet: \(p)" } }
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
        print("engine failures by kind", found, "switches", Self.switches, "strokes", Self.inked)
        XCTAssertGreaterThan(Self.switches, 1000); XCTAssertGreaterThan(Self.inked, 1000)
    }
}
