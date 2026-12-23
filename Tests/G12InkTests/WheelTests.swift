import XCTest
import G12Core

/// Rules 23-25 and 27, written again from the text.
struct WheelModel {
    let center: CGPoint, start: Double; var armed: Bool, group: Int?, item: Int?, open = false, since = 0.0, visible = false
    /// False close to a limit, where rounding decides.
    var sure = true, showSure = true
    /// Close to a limit of resting or going round: both results are correct, and nothing else hangs on it.
    var close = false
    /// The first ring: the other group that the pen is in, and all its places since it came there.
    var count: (group: Int, places: [(t: Double, p: CGPoint)])?
    /// Rests or goes round, compared with the places of the stay from `switchTime` to 1 s old. nil = too close to a limit.
    private func fits(_ places: [(t: Double, p: CGPoint)], _ p: CGPoint, _ t: Double) -> Bool? {
        let d = hypot(p.x - center.x, p.y - center.y), all = places.reversed().map { (age: t - $0.t, away: hypot(p.x - $0.p.x, p.y - $0.p.y), farther: d - hypot($0.p.x - center.x, $0.p.y - center.y)) }   // newest first
        func decide(_ young: Double, _ old: Double, _ rest: Double, _ far: Double, _ out: Double) -> Bool {
            let old = all.filter { $0.age >= Wheel.switchTime + young && $0.age <= 1 + old }; guard let newest = old.first else { return false }
            return newest.away <= 3 + rest || (old.first { $0.away >= 12 + far }.map { $0.farther <= 2 + out } ?? false)
        }
        let now = decide(0, 0, 0, 0, 0), e = 0.0005, m = 0.02
        if all.contains(where: { abs($0.age - Wheel.switchTime) <= e || abs($0.age - 1) <= e || abs($0.away - 3) <= m || abs($0.away - 12) <= m || abs($0.farther - 2) <= m }) {
            for k in 0..<32 { func s(_ bit: Int, _ v: Double) -> Double { k >> bit & 1 == 0 ? v : -v }; if decide(s(0, e), s(1, e), s(2, m), s(3, m), s(4, m)) != now { return nil } }
        }
        return now
    }
    init(at p: CGPoint, time: Double, screen: CGRect) {
        let b = screen.insetBy(dx: Wheel.outer, dy: Wheel.outer); center = P(min(max(p.x, b.minX), b.maxX), min(max(p.y, b.minY), b.maxY)); start = time
        armed = hypot(p.x - center.x, p.y - center.y) <= Wheel.inner; move(p, time)
    }
    static func turn(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }
    static func nearest(_ v: Double, _ all: [Double]) -> (Int, Double, Double) { let s = all.enumerated().map { ($0.offset, turn(v, $0.element)) }.sorted { $0.1 < $1.1 }; return (s[0].0, s[0].1, s.count > 1 ? s[1].1 : 360) }
    mutating func move(_ p: CGPoint, _ t: Double) {
        sure = true; close = false; visible = visible || t - start >= Wheel.showTime; showSure = abs(t - start - Wheel.showTime) > 0.001
        let d = hypot(p.x - center.x, p.y - center.y), v = atan2(p.x - center.x, center.y - p.y) * 180 / .pi + 360
        if abs(d - Wheel.deadZone) < 0.1 || abs(d - Wheel.inner) < 0.1 { sure = false }
        if d <= Wheel.inner { armed = true }; guard armed else { return }
        let before = count; count = nil
        if d < Wheel.deadZone { group = nil; item = nil; open = false; return }
        if !open {
            let n = Self.nearest(v, Wheel.groups.indices.map { Wheel.angle(group: $0) }); if n.2 - n.1 < 0.2 { sure = false }
            // The time was over between two reports, and this report is already in another group: both results are correct.
            if n.0 != group { if group != nil, t - since >= Wheel.dwellTime - 0.001 { sure = false }; group = n.0; since = t }
            if d >= Wheel.inner || t - since >= Wheel.dwellTime { open = true }; if abs(t - since - Wheel.dwellTime) < 0.001 { sure = false }
        }
        else if d < Wheel.inner, let g = group {
            let n = Self.nearest(v, Wheel.groups.indices.map { Wheel.angle(group: $0) }), past = (Self.turn(v, Wheel.angle(group: g)) - n.1) / 2
            if abs(past - 4) < 0.2 || (past > 4 && (n.2 - n.1) / 2 < 4.2) { sure = false }     // also: 4 degrees from the border of a third group
            if n.0 != g, past > 4 {
                let c = (before?.group == n.0 ? before!.places.filter { t - $0.t < 1.01 } : []) + [(t, p)]; count = (n.0, c)
                let now = fits(c, p, t); if now == nil { close = true }
                if now == true { group = n.0; count = nil }
            }
        }
        item = nil
        if open, d >= Wheel.inner, let g = group {
            let n = Self.nearest(v, Wheel.groups[g].items.indices.map { Wheel.angle(group: g, item: $0) }); if n.2 - n.1 < 0.2 || abs(n.1 - 15) < 0.2 { sure = false }
            if n.1 <= 15 { item = n.0 }
        }
    }
    var action: Action? { group.flatMap { g in item.map { Wheel.groups[g].items[$0] } } }
}

final class WheelTests: XCTestCase {
    static let area = CGRect(x: 0, y: 0, width: 4096, height: 4096)      // one tablet step is one screen point
    private func rig(_ x: Int = 2000, _ y: Int = 2000, screen: CGRect = area) -> Rig {
        let r = Rig(screen: screen, tablet: [0: D]); r.report(x, y); r.press(0); r.quiet(0.05); r.report(x + 1, y); r.report(x, y); r.clear(); XCTAssertTrue(r.engine.drawing); return r
    }
    private func open(_ r: Rig) { r.pen = 2; r.report(); XCTAssertNotNil(r.wheel) }
    private func close(_ r: Rig) { r.pen = 0; r.report(); r.stay(0.04) }
    private func go(_ r: Rig, _ angle: Double, _ d: Double) { let c = r.wheel!.center, a = angle * .pi / 180; r.report(Int((c.x + d * sin(a)).rounded()), Int((c.y - d * cos(a)).rounded())) }
    private var all: [(Int, Int, Action)] { Wheel.groups.enumerated().flatMap { g in g.element.items.enumerated().map { (g.offset, $0.offset, $0.element) } } }
    /// One stroke, one undone stroke: so undo, redo and clear are visible.
    private func prepare(_ r: Rig) { r.stroke(to: 2100, 2100); r.stay(0.02); r.stroke(to: 2200, 2000); r.press(slot(.ink(.undo))); r.report(2000, 2000); XCTAssertEqual(r.strokes.count, 1) }
    private func assertDone(_ r: Rig, _ a: Action, _ msg: String, line: UInt = #line) {
        if a == D { XCTAssertEqual(r.drawings, [true, false], msg, line: line); return }
        guard case let .ink(c) = a else { return XCTFail("\(a) \(msg)", line: line) }
        var want = InkSheet(); want.perform(c, time: 0); XCTAssertEqual(r.drawings, [true], msg, line: line)
        XCTAssertEqual(r.ink.tool, want.tool, msg, line: line); XCTAssertEqual(r.ink.color, want.color, msg, line: line); XCTAssertEqual(r.ink.shape, want.shape, msg, line: line); XCTAssertEqual(r.ink.width, want.width, msg, line: line)
        XCTAssertEqual(r.strokes.count, c == .undo || c == .clear ? 0 : c == .redo ? 2 : 1, msg, line: line)
    }

    func testI29_groups() {
        XCTAssertEqual(Wheel.groups.map(\.title), ["Color", "Tool", "Shape", "Width", "Edit"]); let items = Wheel.groups.flatMap(\.items)
        let want: [Action] = [InkCommand.red, .blue, .green, .yellow, .black, .white, .pen, .marker, .fading, .eraser, .freehand, .line, .arrow, .box, .circle, .thin, .medium, .thick, .extraThick, .undo, .redo, .clear].map { .ink($0) } + [D]
        XCTAssertEqual(items.count, want.count); XCTAssertEqual(Set(items), Set(want)); XCTAssertEqual([Wheel.deadZone, Wheel.inner, Wheel.outer, Wheel.showTime, Wheel.dwellTime, Wheel.switchTime], [24, 76, 150, 0.12, 0.25, 0.1])
        for g in Wheel.groups.indices { let a = Wheel.angle(group: g); XCTAssertLessThanOrEqual(WheelModel.nearest(a + 360, Wheel.groups[g].items.indices.map { Wheel.angle(group: g, item: $0) }).1, 15, "a straight move gives an item") }
        XCTAssertTrue(Settings.inkSet.penButtons[1] == .wheel)
    }
    func testI25_slowPathToEachItem() {
        for (g, i, a) in all { let r = rig(); prepare(r); open(r); r.stay(0.2); XCTAssertNil(r.wheel?.group); XCTAssertTrue(r.wheel!.isVisible)
            go(r, Wheel.angle(group: g), 50); XCTAssertEqual(r.wheel?.group, g); XCTAssertFalse(r.wheel!.isOpen); r.stay(0.3); XCTAssertTrue(r.wheel!.isOpen, "dwell"); XCTAssertNil(r.wheel?.item)
            go(r, Wheel.angle(group: g, item: i), 60); go(r, Wheel.angle(group: g, item: i), 110); XCTAssertEqual(r.wheel?.group, g); XCTAssertEqual(r.wheel?.item, i); XCTAssertEqual(r.wheel?.action, a); r.stay(0.5); close(r)
            XCTAssertNil(r.wheel); assertDone(r, a, "\(a)"); r.stay(0.5); assertDone(r, a, "\(a), once"); r.assertQuiet()
        }
    }
    func testI26_fastFlickToEachItem() {
        for (g, i, a) in all { let r = rig(); prepare(r); open(r); go(r, Wheel.angle(group: g), 45); go(r, Wheel.angle(group: g), 90); go(r, Wheel.angle(group: g, item: i), 130); XCTAssertEqual(r.wheel?.action, a); XCTAssertFalse(r.wheel!.isVisible)
            close(r); XCTAssertNil(r.wheel); XCTAssertFalse(r.wheels.contains { $0?.isVisible == true }); assertDone(r, a, "\(a)"); r.assertQuiet() }
    }
    func testI26_oneStraightMove() {
        for g in Wheel.groups.indices { for d in [80.0, 150, 900] {
            let r = rig(); prepare(r); open(r); go(r, Wheel.angle(group: g), d); let a = r.wheel?.action; XCTAssertEqual(r.wheel?.group, g); XCTAssertNotNil(a, "group \(g) at \(d)"); r.pen = 0; r.report(); r.stay(0.04); if let a { assertDone(r, a, "group \(g) at \(d)") }
        } }
    }
    func testI26_releaseWithoutAnItem() {
        for way in 0..<4 {
            let r = rig(); prepare(r); let old = r.ink; open(r)
            switch way { case 0: break; case 1: go(r, 0, 50); case 2: go(r, 0, 50); r.stay(0.4); default: go(r, Wheel.angle(group: 1), 120); XCTAssertNotNil(r.wheel?.item); go(r, 0, 10); XCTAssertNil(r.wheel?.group); XCTAssertNil(r.wheel?.item); XCTAssertFalse(r.wheel!.isOpen) }
            close(r); XCTAssertNil(r.wheel); XCTAssertEqual(r.strokes, old.strokes); XCTAssertEqual(r.ink.tool, old.tool); XCTAssertEqual(r.ink.color, old.color); XCTAssertEqual(r.drawings, [true])
        }
    }
    func testI24_deadZoneThenAnotherGroup() {
        for g in Wheel.groups.indices { for h in Wheel.groups.indices {
            let r = rig(); open(r); go(r, Wheel.angle(group: g), 100); XCTAssertEqual(r.wheel?.group, g)
            for v in stride(from: 0.0, to: 360, by: 30) { go(r, v, 100); XCTAssertEqual(r.wheel?.group, g, "the group stays"); go(r, v, 40); XCTAssertEqual(r.wheel?.group, g, "one report in the first ring is too short"); XCTAssertNil(r.wheel?.item) }
            go(r, 0, 5); go(r, Wheel.angle(group: h), 100); XCTAssertEqual(r.wheel?.group, h); close(r)
        } }
    }
    func testI24_groupChangesBeforeItOpens() {
        let r = rig(); open(r); for g in [0, 1, 2, 3, 4, 0] { go(r, Wheel.angle(group: g), 50); r.stay(0.15); XCTAssertEqual(r.wheel?.group, g); XCTAssertFalse(r.wheel!.isOpen, "the time starts again") }; r.stay(0.15); XCTAssertTrue(r.wheel!.isOpen); close(r)
    }

    // MARK: Rule 24, the first ring

    private var pairs: [(Int, Int)] { Wheel.groups.indices.flatMap { g in Wheel.groups.indices.filter { $0 != g }.map { (g, $0) } } }
    /// The wheel is open in a group, the pen is at its place in the first ring.
    private func opened(_ g: Int, _ r: Rig? = nil, at d: Double = 50) -> Rig {
        let r = r ?? rig(); if r.wheel == nil { open(r) }; go(r, Wheel.angle(group: g), d); r.stay(0.3); XCTAssertEqual(r.wheel?.group, g); XCTAssertEqual(r.wheel?.isOpen, true); return r
    }
    func testI24_eachGroupToEachOtherByReport() {
        for (g, h) in pairs {
            for i in Wheel.groups[h].items.indices {
                let r = rig(); prepare(r); _ = opened(g, r); r.autoTick = false; go(r, Wheel.angle(group: h), 50); XCTAssertEqual(r.wheel?.group, g)
                r.stay(0.097); XCTAssertEqual(r.wheel?.group, g, "0.096 s, \(g) to \(h)"); r.report(); XCTAssertEqual(r.wheel?.group, h, "0.102 s, \(g) to \(h)"); XCTAssertTrue(r.wheel!.isOpen); XCTAssertNil(r.wheel?.item)
                r.autoTick = true; go(r, Wheel.angle(group: h), 90); go(r, Wheel.angle(group: h, item: i), 110); let a = Wheel.groups[h].items[i]; XCTAssertEqual(r.wheel?.action, a); close(r); assertDone(r, a, "\(g) to \(h), \(a)"); r.assertQuiet()
            }
        }
    }
    func testI24_eachGroupToEachOtherByTick() {
        for (g, h) in pairs {
            let r = opened(g); r.autoTick = false; go(r, Wheel.angle(group: h), 50); let t = r.t; r.stay(0.06)
            r.engine.tick(at: t + 0.09); XCTAssertEqual(r.wheel?.group, g); r.engine.tick(at: t + 0.099); XCTAssertEqual(r.wheel?.group, g, "just under"); let n = r.wheels.count
            r.engine.tick(at: t + 0.101); XCTAssertEqual(r.wheel?.group, h, "just over, \(g) to \(h)"); XCTAssertTrue(r.wheel!.isOpen); XCTAssertEqual(r.wheels.count, n + 1, "onWheel tells it once")
        }
    }
    func testI24_fourDegreesPastTheBorder() {
        let n = Wheel.groups.count
        for g in 0..<n { for side in [1, n - 1] {
            let h = (g + side) % n, a = Wheel.angle(group: g), s = side == 1 ? 1.0 : -1, border = a + s * WheelModel.turn(a, Wheel.angle(group: h)) / 2
            for d in [35.0, 70] { for (past, changes) in [(-3.0, false), (1.5, false), (d > 50 ? 3.2 : 2.5, false), (d > 50 ? 4.8 : 5.5, true), (15, true)] {
                let r = opened(g); go(r, border + s * past, d); r.stay(1); XCTAssertEqual(r.wheel?.group, changes ? h : g, "\(g) to \(h), \(past) degrees at \(d)")
            } }
        } }
    }
    func testI24_leavingThePartStartsTheCountAgain() {
        for (g, h) in pairs {
            let r = opened(g); for _ in 0..<5 { go(r, Wheel.angle(group: h), 50); r.stay(0.08); go(r, Wheel.angle(group: g), 50); r.stay(0.02) }; XCTAssertEqual(r.wheel?.group, g)
            for k in Wheel.groups.indices where k != g && k != h { for _ in 0..<4 { go(r, Wheel.angle(group: h), 50); r.stay(0.08); go(r, Wheel.angle(group: k), 50); r.stay(0.08) }; XCTAssertEqual(r.wheel?.group, g, "the time counts for one group only") }
        }
    }
    func testI24_quickPassOverANeighbor() {
        let n = Wheel.groups.count
        for g in 0..<n { for s in [1, n - 1] { for ms in [30.0, 60, 90] {
            let r = opened(g), from = r.wheels.count, k = (g + 2 * s) % n, a = Wheel.angle(group: g), turn = (s == 1 ? 1 : -1) * WheelModel.turn(a, Wheel.angle(group: k)), steps = Int(ms / 6)
            for i in 1...steps { go(r, a + turn * Double(i) / Double(steps), 50) }
            XCTAssertEqual(r.wheel?.group, g); r.stay(0.12); XCTAssertEqual(r.wheel?.group, k); XCTAssertFalse(r.wheels[from...].contains { $0?.group == (g + s) % n }, "\(g) to \(k) in \(ms) ms")
        } } }
    }
    func testI24_straightMoveToEachItemAtEachSpeed() {
        var wrong: [String: Int] = [:], moves = 0
        for (g, i, a) in all { for end in [90.0, 110, 150] { for speed in [50.0, 60, 75, 100, 130, 170, 220, 300, 450, 700, 1200, 3000, 1e5] {
            let r = opened(g), c = r.wheel!.center, u = Wheel.angle(group: g) * .pi / 180, w = Wheel.angle(group: g, item: i) * .pi / 180
            let p = P(c.x + 50 * sin(u), c.y - 50 * cos(u)), q = P(c.x + end * sin(w), c.y - end * cos(w)), n = max(1, Int((hypot(q.x - p.x, q.y - p.y) / speed / 0.006).rounded(.up)))
            for k in 1...n { let f = Double(k) / Double(n); r.report(Int((p.x + (q.x - p.x) * f).rounded()), Int((p.y + (q.y - p.y) * f).rounded())) }
            moves += 1; if r.wheel?.group != g || r.wheel?.action != a { wrong["\(a.title) to \(Int(end)): at \(Int(speed))", default: 0] += 1 }
        } } }
        print("straight moves \(moves), wrong \(wrong.count)"); XCTAssertEqual(wrong.keys.sorted(), [], "points/s")
    }
    func testI24_neverChangesAtInnerOrFarther() {
        for g in Wheel.groups.indices { for d in [77.5, 100, 400] {
            let r = opened(g); go(r, Wheel.angle(group: g), d); for v in stride(from: 0.0, to: 360, by: 24) { go(r, v, d); r.stay(0.3); XCTAssertEqual(r.wheel?.group, g, "\(v) degrees at \(d)"); XCTAssertTrue(r.wheel!.isOpen) }
        } }
    }
    func testI24_dipBackIntoTheFirstRing() {
        for (g, h) in pairs {
            let r = opened(g); func out() { go(r, Wheel.angle(group: h), 100); r.stay(0.05) }; func dip(_ s: Double) { go(r, Wheel.angle(group: h), 60); r.stay(s) }
            out(); XCTAssertEqual(r.wheel?.group, g); for _ in 0..<4 { dip(0.07); XCTAssertEqual(r.wheel?.group, g); out(); XCTAssertEqual(r.wheel?.group, g, "outside clears the count") }
            dip(0.11); XCTAssertEqual(r.wheel?.group, h); XCTAssertNil(r.wheel?.item); out(); XCTAssertEqual(r.wheel?.group, h); XCTAssertNotNil(r.wheel?.item); dip(0.3); XCTAssertEqual(r.wheel?.group, h)
        }
    }
    func testI24_deadZoneClearsAll() {
        for (g, h) in pairs {
            let r = opened(g); go(r, Wheel.angle(group: h), 50); r.stay(0.08); go(r, 0, 10); XCTAssertNil(r.wheel?.group); XCTAssertNil(r.wheel?.item); XCTAssertFalse(r.wheel!.isOpen); r.stay(0.5); XCTAssertNil(r.wheel?.group); XCTAssertFalse(r.wheel!.isOpen)
            go(r, Wheel.angle(group: h), 50); XCTAssertEqual(r.wheel?.group, h, "not open: the nearest group at once"); XCTAssertFalse(r.wheel!.isOpen); go(r, Wheel.angle(group: g), 50); XCTAssertEqual(r.wheel?.group, g); r.stay(0.2); XCTAssertFalse(r.wheel!.isOpen); r.stay(0.07); XCTAssertTrue(r.wheel!.isOpen)
        }
    }
    /// The pen comes to the other part, rests, and is at another place just when `switchTime` is over. Returns the group then.
    private func after(_ g: Int, _ h: Int, from: (Double, Double), to: (Double, Double), tick: Bool) -> (r: Rig, away: Double, farther: Double) {
        let r = opened(g), c = r.wheel!.center, a = Wheel.angle(group: h); r.autoTick = false; go(r, a + from.0, from.1); let p = r.here; r.stay(tick ? 0.085 : 0.097); XCTAssertEqual(r.wheel?.group, g)
        go(r, a + to.0, to.1); if tick { XCTAssertEqual(r.wheel?.group, g, "0.09 s"); r.engine.tick(at: r.t + 0.011) }
        return (r, hypot(r.here.x - p.x, r.here.y - p.y), hypot(r.here.x - c.x, r.here.y - c.y) - hypot(p.x - c.x, p.y - c.y))
    }
    func testI24_restingOrGoingRound() {
        var yes = 0, no = 0, wrong: [String] = []
        for (g, h) in pairs { for tick in [false, true] { for s in [1.0, -1] {
            for (from, to) in [((0.0, 50.0), (0.0, 50.0)), ((0, 50), (0, 53)), ((0, 50), (0, 47)), ((0, 50), (3 * s, 50)), ((0, 50), (4.5 * s, 50)), ((0, 50), (0, 54)), ((0, 50), (2 * s, 48)), ((0, 50), (0, 56)), ((0, 50), (0, 44)), ((0, 50), (7 * s, 50)), ((0, 50), (11 * s, 50)), ((-8 * s, 50), (8 * s, 50)), ((-8 * s, 50), (8 * s, 51)), ((-10 * s, 50), (12 * s, 54)), ((-10 * s, 50), (12 * s, 60)), ((-10 * s, 60), (12 * s, 45)),
                               ((0, 70), (0, 55)), ((0, 70), (0, 62)), ((0, 45), (0, 60)), ((0, 30), (0, 70)), ((-20 * s, 30), (20 * s, 30)), ((-6 * s, 70), (6 * s, 70)), ((-3 * s, 70), (3 * s, 70))] {
                let x = after(g, h, from: from, to: to, tick: tick); if abs(x.away - 3) < 0.02 || abs(x.away - 12) < 0.02 || abs(x.farther - 2) < 0.02 { continue }
                let fits = x.away <= 3 || (x.away >= 12 && x.farther <= 2); if fits { yes += 1 } else { no += 1 }
                if x.r.wheel?.group != (fits ? h : g) { wrong.append("\(g) to \(h), \(from) to \(to), tick \(tick), away \(x.away), farther \(x.farther): \(String(describing: x.r.wheel?.group))") }
            }
        } } }
        print("rests or goes round: \(yes) change, \(no) stay"); XCTAssertGreaterThan(yes, 300); XCTAssertGreaterThan(no, 300); XCTAssertEqual(wrong, [])
    }
    func testI24_middleCaseChangesWhenALaterReportOrTickFits() {
        for (g, h) in pairs { let a = Wheel.angle(group: h)
            for to in [(0.0, 57.0), (0, 43), (9, 50), (-9, 50)] {
                var x = after(g, h, from: (0, 50), to: to, tick: false); let r = x.r; XCTAssertTrue(x.away > 4.5 && x.away < 11.5); XCTAssertEqual(r.wheel?.group, g)
                r.stay(0.091); XCTAssertEqual(r.wheel?.group, g, "still compared with the old place"); r.stay(0.013); XCTAssertEqual(r.wheel?.group, h, "rests now, by report")
                x = after(g, h, from: (0, 50), to: to, tick: false); x.r.stay(0.091); XCTAssertEqual(x.r.wheel?.group, g); x.r.engine.tick(at: x.r.t + 0.004); XCTAssertEqual(x.r.wheel?.group, g); x.r.engine.tick(at: x.r.t + 0.0115); XCTAssertEqual(x.r.wheel?.group, h, "rests now, by tick")
            }
            var x = after(g, h, from: (-12, 50), to: (-3, 50), tick: false); XCTAssertEqual(x.r.wheel?.group, g); go(x.r, a + 8, 50); XCTAssertEqual(x.r.wheel?.group, h, "goes round now")
            x = after(g, h, from: (0, 50), to: (0, 57), tick: false); go(x.r, a, 51); XCTAssertEqual(x.r.wheel?.group, h, "back at the old place")
            x = after(g, h, from: (0, 50), to: (0, 57), tick: false); go(x.r, a, 90); x.r.stay(0.3); XCTAssertEqual(x.r.wheel?.group, g, "then out")
        }
    }
    func testI24_movingInwardAndOutward() {
        for (g, h) in pairs { let a = Wheel.angle(group: h)
            for speed in [15.0, 20, 40, 70, 90, 120, 150, 300] { let r = opened(g); var d = 74.0; while d > 27 { go(r, a, d); d -= speed * 0.006 }; XCTAssertEqual(r.wheel?.group, h, "inward at \(speed) points/s") }
            for (speed, changes) in [(20.0, true), (70, false), (90, false), (150, false), (300, false)] { let r = opened(g); var d = 27.0; while d < 74 { go(r, a, d); d += speed * 0.006 }; XCTAssertEqual(r.wheel?.group, changes ? h : g, "outward at \(speed) points/s") }
        }
    }
    func testI24_aBreakInTheStayStartsItAgain() {
        let n = Wheel.groups.count
        for (g, h) in pairs { let a = Wheel.angle(group: h), b = Wheel.angle(group: g), s = (h - g + n) % n <= n / 2 ? 1.0 : -1
            var breaks: [(String, Double, Double)] = [("own group", b, 50), ("outside", a, 80)]
            if [1, n - 1].contains((h - g + n) % n) { breaks.append(("2 degrees past the border", b + s * (WheelModel.turn(a, b) / 2 + 2), 70)) }
            for k in Wheel.groups.indices where k != g && k != h { breaks.append(("group \(k)", Wheel.angle(group: k), 50)) }
            for (name, v, d) in breaks {
                let r = opened(g); r.autoTick = false; go(r, a, 50); r.stay(0.09); go(r, v, d); go(r, a, 50); r.stay(0.097); XCTAssertEqual(r.wheel?.group, g, "\(name): one report is a break"); r.report(); XCTAssertEqual(r.wheel?.group, h, "\(name): 0.1 s after the break")
            }
            let r = opened(g); r.autoTick = false; go(r, a, 50); r.stay(0.09); go(r, a, 10); XCTAssertFalse(r.wheel!.isOpen); go(r, a, 50); XCTAssertEqual(r.wheel?.group, h); r.stay(0.2); XCTAssertFalse(r.wheel!.isOpen, "after the dead zone the wheel must open again")
        }
    }
    func testI24_straightMovesAtMoreSpeedsAndTickTimes() {
        var wrong: [String] = [], moves = 0
        for (g, i, a) in all { for end in [80.0, 100, 130, 200] { for speed in stride(from: 50.0, through: 400, by: 10) {
            let r = opened(g), c = r.wheel!.center, u = Wheel.angle(group: g) * .pi / 180, w = Wheel.angle(group: g, item: i) * .pi / 180; for _ in 0..<(moves % 5) { r.report() }
            let p = P(c.x + 50 * sin(u), c.y - 50 * cos(u)), q = P(c.x + end * sin(w), c.y - end * cos(w)), n = max(1, Int((hypot(q.x - p.x, q.y - p.y) / speed / 0.006).rounded(.up)))
            for k in 1...n { let f = Double(k) / Double(n); r.report(Int((p.x + (q.x - p.x) * f).rounded()), Int((p.y + (q.y - p.y) * f).rounded())) }
            moves += 1; if r.wheel?.group != g || r.wheel?.action != a { wrong.append("\(a.title) to \(Int(end)) at \(Int(speed)): \(r.wheel?.action?.title ?? "none")") }
        } } }
        print("more straight moves \(moves), wrong \(wrong.count)"); XCTAssertEqual(wrong, [])
    }
    /// Each speed from very slow follows the pen; only a pass that is in each part for less than `switchTime` does not.
    func testI24_aroundTheRing() {
        let n = Wheel.groups.count
        for start in 0..<n { for way in [1.0, -1] { for d in [30.0, 50, 72] {
            let slow = [15.0, 25, 32, 40, 50, 60, 80, 100, 120, 200].map { $0 / d * 180 / .pi }
            for (speed, follows) in slow.map({ ($0, true) }) + [(360, true), (1000, false), (2000, false)] where start == 0 || (speed > 40 && speed < 140) {
                let r = opened(start, at: d), from = r.wheels.count, a = Wheel.angle(group: start); var v = 0.0; while v < 400 { v += speed * 0.006; go(r, a + way * v, d); XCTAssertTrue(r.wheel!.isOpen); XCTAssertNil(r.wheel?.item) }
                var seen = [start]; for w in r.wheels[from...] { if let x = w?.group, x != seen[seen.count - 1] { seen.append(x) } }
                XCTAssertEqual(seen, follows ? (0...n).map { ((start + (way > 0 ? $0 : -$0)) % n + n) % n } : [start], "\(speed * .pi / 180 * d) points/s, \(speed) degrees/s at \(d)")
                if !follows { go(r, Wheel.angle(group: 2), d); r.stay(0.15); XCTAssertEqual(r.wheel?.group, 2, "changes when the pen stops") }
            }
        } } }
    }
    /// One second is the oldest place. The pen goes to and fro (each 0.102 s, about 5 points), so it does not rest, and only its first place is 12 points from its last one.
    func testI24_placesOlderThanOneSecondDoNotCount() {
        for (g, h) in pairs { for s in [1.0, -1] { for (reports, changes) in [(40, true), (100, true), (165, true), (166, true), (167, false), (168, false), (200, false), (400, false)] {
            let r = opened(g), a = Wheel.angle(group: h); r.autoTick = false; go(r, a - 8 * s, 45); let first = r.here, t = r.t
            for k in 1..<reports { go(r, a + (k / 17 % 2 == 0 ? -3 : 3) * s, 50); XCTAssertEqual(r.wheel?.group, g, "to and fro, report \(k)") }
            // The last place is near the side where the pen was not 0.102 s ago or was: more than 3 points from both.
            go(r, a + 8.5 * s, 46); let away = hypot(r.here.x - first.x, r.here.y - first.y); XCTAssertGreaterThan(away, 12.02)
            XCTAssertEqual(r.wheel?.group, changes ? h : g, "\(g) to \(h), first place \(r.t - t) s old, \(away) points away")
            if !changes { r.stay(0.11); XCTAssertEqual(r.wheel?.group, h, "rests now") }
        } } }
    }
    func testI24_theNewestPlaceThatIsFarEnoughDecides() {
        for (g, h) in pairs { for s in [1.0, -1] { for outerFirst in [true, false] {
            let r = opened(g), a = Wheel.angle(group: h), outer = (a - 8 * s, 60.0), inner = (a, 40.0); r.autoTick = false
            let (one, two) = outerFirst ? (outer, inner) : (inner, outer)
            go(r, one.0, one.1); go(r, two.0, two.1); for _ in 0..<15 { go(r, a - 1 * s, 60) }; XCTAssertEqual(r.wheel?.group, g)
            go(r, a - 1 * s, 60); XCTAssertEqual(r.wheel?.group, g, "0.102 s: near the outer place, or farther out than the inner place")
            go(r, a + 10 * s, 60); XCTAssertEqual(r.wheel?.group, outerFirst ? g : h, "the newest far place is the \(outerFirst ? "inner" : "outer") one")
        } } }
    }
    func testI24_placesBeforeABreakDoNotCount() {
        for (g, h) in pairs { for broken in [true, false] { for (v, d) in [(Wheel.angle(group: g), 50.0), (Wheel.angle(group: h), 80)] {
            let r = opened(g), a = Wheel.angle(group: h); r.autoTick = false; go(r, a - 9, 50); r.stay(0.048); if broken { go(r, v, d) }
            go(r, a + 9, 50); r.stay(0.097); if broken { XCTAssertEqual(r.wheel?.group, g) }; go(r, a + 16, 50); XCTAssertEqual(r.wheel?.group, broken ? g : h, "broken \(broken)")
        } } }
    }
    func testI24_firstRingAtTheEdge() {
        for (x, y) in [(1, 1), (2000, 1), (4094, 1), (4094, 2000), (4094, 4094), (2000, 4094), (1, 4094), (1, 2000), (110, 2000)] { for (g, h) in pairs {
            let r = rig(x, y); open(r); XCTAssertNil(r.wheel?.action); go(r, 0, 5); XCTAssertNil(r.wheel?.group); _ = opened(g, r); go(r, Wheel.angle(group: h), 50); r.stay(0.08); XCTAssertEqual(r.wheel?.group, g); r.stay(0.03); XCTAssertEqual(r.wheel?.group, h, "\(x) \(y)")
            for i in Wheel.groups[h].items.indices { go(r, Wheel.angle(group: h, item: i), 100); XCTAssertEqual(r.wheel?.action, Wheel.groups[h].items[i]) }; r.check([Self.area], finished: false)
        } }
    }
    func testI24_closingInTheMiddleOfACount() {
        let ways: [(String, (Rig) -> Void)] = [("release", { $0.pen = 0; $0.report() }), ("leaves", { $0.leave() }), ("screen", { $0.engine.mapping = Mapping(settings: $0.settings, screen: screenB) }), ("stop", { $0.engine.stopDrawing() }), ("reset", { $0.engine.reset() }), ("disconnect", { $0.engine.disconnect() }), ("draw button", { $0.press(slot(D)) })]
        for (name, f) in ways { for (g, h) in pairs {
            let r = rig(); prepare(r); let old = r.ink; _ = opened(g, r); go(r, Wheel.angle(group: h), 50); r.stay(0.06); f(r); XCTAssertNil(r.wheel, name); let n = r.wheels.count; r.pen = 0; r.report(r.x + 1); r.stay(0.3); r.quiet(0.3)
            XCTAssertEqual(r.wheels.count, n, "\(name): nothing comes later"); XCTAssertEqual(r.strokes, old.strokes); XCTAssertEqual(r.ink.color, old.color); XCTAssertEqual(r.ink.tool, old.tool); XCTAssertEqual(r.ink.shape, old.shape); XCTAssertEqual(r.ink.width, old.width); XCTAssertNil(r.idleTick); r.assertQuiet(name)
            guard r.engine.drawing, name != "screen" else { continue }
            r.report(1500, 1500); open(r); XCTAssertNil(r.wheel?.group); XCTAssertFalse(r.wheel!.isOpen); go(r, Wheel.angle(group: h), 50); r.stay(0.06); XCTAssertFalse(r.wheel!.isOpen, "a new wheel starts from the beginning"); close(r)
        } }
    }
    func testI27_visible() {
        let r = rig(); open(r); r.stay(0.1); XCTAssertFalse(r.wheel!.isVisible); r.stay(0.04); XCTAssertTrue(r.wheel!.isVisible); close(r)
        let q = rig(); open(q); q.quiet(0.09); XCTAssertFalse(q.wheel!.isVisible); q.report(2003); q.quiet(0.06); XCTAssertTrue(q.wheel!.isVisible, "by a tick")
    }
    func testI23_edgesAndCorners() {
        for x in [0, 60, 140, 2000, 3960, 4040, 4095] { for y in [0, 60, 140, 2000, 3960, 4040, 4095] {
            let r = rig(x == 0 ? 2 : x, y); r.report(x, y); prepareAt(r, x, y); open(r); let c = r.wheel!.center; assertNear(c, P(min(max(Double(x), 150), 3946), min(max(Double(y), 150), 3946)), 1.5)
            let far = hypot(Double(x) - c.x, Double(y) - c.y) > Wheel.inner
            if far {
                XCTAssertNil(r.wheel?.group, "\(x) \(y)"); r.stay(0.4); XCTAssertNil(r.wheel?.action); XCTAssertNil(r.wheel?.group); close(r); XCTAssertEqual(r.ink.color, .red); XCTAssertEqual(r.drawings, [true]); r.report(x, y); r.stay(0.05); open(r)
            }
            go(r, Wheel.angle(group: 0), 5)
            for i in Wheel.groups[0].items.indices { go(r, 0, 5); go(r, Wheel.angle(group: 0), 90); go(r, Wheel.angle(group: 0, item: i), 100); XCTAssertEqual(r.wheel?.action, Wheel.groups[0].items[i], "\(x) \(y)") }
            close(r); r.check([Self.area]); r.assertQuiet()
        } }
    }
    private func prepareAt(_ r: Rig, _ x: Int, _ y: Int) { r.report(x, y); XCTAssertEqual(r.engine.drawing, true) }
    func testI22_tipDownBeforeDuringAfter() {
        for lateLift in [false, true] {
            let r = rig(); r.touch(); r.glide(to: 2100, 2100); open(r); XCTAssertEqual(r.strokes.count, 1); XCTAssertNotNil(r.strokes[0].endedAt); assertNear(r.strokes[0].points.last?.at, P(2100, 2100)); let old = r.strokes
            go(r, Wheel.angle(group: 0), 50); go(r, Wheel.angle(group: 0), 100); let want = r.wheel?.action; if !lateLift { r.lift() }; r.stay(0.1); close(r); XCTAssertEqual(r.strokes, old)
            if lateLift { r.glide(to: 2500, 2500); XCTAssertEqual(r.strokes, old, "the tip must lift first"); r.lift() }
            r.stroke(to: 2600, 2200); XCTAssertEqual(r.strokes.count, 2); if case let .ink(c)? = want { var s = InkSheet(); s.perform(c, time: 0); XCTAssertEqual(r.strokes[1].color, s.color) }; r.assertQuiet()
        }
        let r = rig(); open(r); r.touch(); go(r, 0, 60); r.lift(); r.touch(); go(r, 90, 60); XCTAssertEqual(r.strokes, []); close(r); go2(r); XCTAssertEqual(r.strokes, []); r.lift(); r.stroke(to: 2300, 2300); XCTAssertEqual(r.strokes.count, 1); r.assertQuiet()
    }
    private func go2(_ r: Rig) { r.glide(to: 2400, 2100) }
    func testI22_tipLiftsAndTouchesAtTheRelease() {
        let r = rig(); open(r); r.stay(0.05); r.touch(); r.pen = 0; r.report(); r.stay(0.05); r.glide(to: 2300, 2300); XCTAssertEqual(r.strokes, [], "the tip touched while the wheel was open"); r.lift(); r.assertQuiet()
    }
    func testI22_outsideOfDrawing() {
        let r = Rig(tablet: [0: D, 1: .wheel], hold: [2: .wheel], penButtons: [.none, .wheel]); r.report(); r.pen = 2; r.report(); r.stay(0.3); r.report(2300); r.pen = 0; r.report(); r.press(1); r.down(2); r.stay(0.4); r.up(2); XCTAssertTrue(r.wheels.allSatisfy { $0 == nil }); r.assertQuiet()
        r.pen = 2; r.report(); r.press(0); r.report(2400); XCTAssertNil(r.wheel, "it was pressed before drawing began"); r.pen = 0; r.report(); r.stay(0.05); r.pen = 2; r.report(); XCTAssertNotNil(r.wheel)
    }
    func testI28_closesAndChoosesNothing() {
        let ways: [(String, (Rig) -> Void)] = [("leaves", { $0.leave() }), ("screen", { $0.engine.mapping = Mapping(settings: $0.settings, screen: screenB) }), ("stop", { $0.engine.stopDrawing() }), ("reset", { $0.engine.reset() }), ("disconnect", { $0.engine.disconnect() }), ("draw button", { $0.press(slot(D)) })]
        for (name, f) in ways { for (g, i, a) in all {
            let r = rig(); prepare(r); let old = r.ink; open(r); go(r, Wheel.angle(group: g), 50); go(r, Wheel.angle(group: g), 100); go(r, Wheel.angle(group: g, item: i), 100); XCTAssertEqual(r.wheel?.action, a); f(r)
            XCTAssertNil(r.wheel, name); XCTAssertNotNil(r.wheels.dropLast().last ?? nil); r.report(r.x + 3); r.pen = 0; r.report(r.x + 1); r.stay(0.1)
            XCTAssertEqual(r.ink.tool, old.tool, name); XCTAssertEqual(r.ink.color, old.color, name); XCTAssertEqual(r.ink.shape, old.shape, name); XCTAssertEqual(r.ink.width, old.width, name); XCTAssertEqual(r.strokes, old.strokes, "\(name) \(a)")
            XCTAssertEqual(r.drawings, ["stop", "reset", "draw button"].contains(name) ? [true, false] : [true], name); r.assertQuiet(name); r.check([Self.area, screenB], finished: false)
        } }
    }
    func testI22_tabletButtonsWhileOpen() {
        for s in 0..<12 where Settings.inkSet.tabletButtons[s] != D && Settings.inkSet.holdButtons[s] != D { for long in [false, true] {
            let r = rig(); prepare(r); open(r); r.down(s); if long { r.stay(0.4) }; r.touch(); go(r, Wheel.angle(group: 0), 50); go(r, Wheel.angle(group: 0), 100); r.up(s); r.lift(); close(r)
            XCTAssertNil(r.wheel); XCTAssertNil(r.strokes.first { $0.endedAt == nil }); XCTAssertLessThanOrEqual(r.strokes.count, 2); XCTAssertEqual(r.guide, Guide(), "button \(s)"); r.assertQuiet("button \(s)"); r.check([Self.area], finished: false)
            let n = r.strokes.count; r.report(1500, 1500); r.stroke(to: 1700, 1900); XCTAssertEqual(r.strokes.count + (r.ink.tool == .eraser ? 1 : 0), n + 1, "button \(s)"); XCTAssertEqual(r.drawings, [true])
        } }
    }
    func testI26_veryShortPress() {
        for bounce in [false, true] {
            let r = rig(); prepare(r); r.settles = false; r.pen = 2; r.report(); if bounce { r.pen = 0; r.report(); r.pen = 2; r.report() }; go(r, Wheel.angle(group: 0), 100); let a = r.wheel?.action; XCTAssertNotNil(a); r.pen = 0; r.report(); r.stay(0.1)
            XCTAssertNil(r.wheel); if let a { assertDone(r, a, "released after a few ms") }; XCTAssertEqual(r.wheels.filter { $0 == nil }.count, 1)
        }
    }
    func testI22_identifying() { let r = rig(); r.engine.identifying = true; r.pen = 2; r.report(); r.stay(0.3); XCTAssertNil(r.wheel); r.pen = 0; r.report() }
    func testI23to27_randomAgainstAModel() {
        var compared = 0, chosen = 0, switched = 0, stopped = 0
        for seed in 1...2500 as ClosedRange<UInt64> {
            var g = Gen(seed: seed); let edge = g.int(3) == 0
            let r = rig(edge ? g.int(4096) : 1000 + g.int(2000), edge ? g.int(300) : 1000 + g.int(2000)); r.pen = 2; r.report(); r.autoTick = false; guard r.wheel != nil else { return XCTFail("seed \(seed): no wheel") }
            var m = WheelModel(at: r.here, time: r.t, screen: Self.area), log = "", hard = !m.sure
            func compare() -> String? {
                hard = hard || !m.sure || (m.close && r.wheel?.group != m.group); if hard { return nil }; compared += 1; guard let w = r.wheel else { return "closed" }
                if w.group != m.group || w.item != m.item || w.isOpen != m.open || (m.showSure && w.isVisible != m.visible) || w.action != m.action || hypot(w.center.x - m.center.x, w.center.y - m.center.y) > 0.01 { return "group \(String(describing: w.group)) item \(String(describing: w.item)) open \(w.isOpen) visible \(w.isVisible) center \(w.center), expected \(m)" }
                return nil
            }
            if let e = compare() { return XCTFail("seed \(seed) at the press: \(e)") }
            var x = Double(r.x), y = Double(r.y), error: String?
            /// One report, and before some reports a tick. The model sees both.
            func step(_ nx: Int? = nil, _ ny: Int? = nil) {
                let old = m.group; if g.int(4) == 0, error == nil { let u = r.t + 0.003; r.engine.tick(at: u); m.move(r.here, u); log += "tick \(u)\n"; error = compare() }
                r.report(nx, ny); m.move(r.here, r.t); log += "\(r.t) \(r.here)\n"; if m.open, old != nil, m.group != old { switched += 1 }; if error == nil { error = compare() }
            }
            for _ in 0..<40 {
                if g.int(3) == 0 { for _ in 0..<g.int(35) { step() } }
                else if g.int(3) == 0 {     // a steady move, straight or round the center
                    let speed = [25.0, 50, 80, 120, 200, 400][g.int(6)] * 0.006, way = Double(g.int(360)) * .pi / 180, round = g.int(2) == 0, x0 = r.here.x, y0 = r.here.y, d = max(1, hypot(x0 - m.center.x, y0 - m.center.y)), a = atan2(x0 - m.center.x, m.center.y - y0), s = g.int(2) == 0 ? 1.0 : -1
                    for k in 1...(10 + g.int(40)) { let q = speed * Double(k); let nx = round ? m.center.x + d * sin(a + s * q / d) : x0 + q * sin(way), ny = round ? m.center.y - d * cos(a + s * q / d) : y0 - q * cos(way); step(min(4095, max(0, Int(nx.rounded()))), min(4095, max(0, Int(ny.rounded())))) }
                } else {
                    let slow = g.int(3) == 0, from = r.here
                    for _ in 0..<20 {       // not close to a limit
                        var v = Double(g.int(3600)) * .pi / 1800, d = Double([10, 30, 40, 50, 60, 70, 100, 200][g.int(8)])
                        if slow { v = atan2(from.x - m.center.x, m.center.y - from.y) + Double(g.int(41) - 20) * .pi / 180; d = max(5, hypot(from.x - m.center.x, from.y - m.center.y) + Double(g.int(17) - 8)) }
                        x = min(4095, max(0, m.center.x + d * sin(v))); y = min(4095, max(0, m.center.y - d * cos(v)))
                        var t = m; t.move(r.engine.mapping.point(x: Int(x), y: Int(y)), r.t + 0.006); if t.sure { break }
                    }
                    step(Int(x), Int(y))
                }
                if let e = error { return XCTFail("seed \(seed): \(e)\n\(log)") }; if hard { break }
            }
            if !hard, m.open, let old = m.group {       // at the end often out to an item
                let i = g.int(Wheel.groups[old].items.count), v = Wheel.angle(group: old, item: i) * .pi / 180; step(Int(min(4095, max(0, m.center.x + 110 * sin(v)))), Int(min(4095, max(0, m.center.y - 110 * cos(v))))); if let e = error { return XCTFail("seed \(seed), last move: \(e)\n\(log)") }
            }
            if hard { stopped += 1 }
            if !hard, let a = m.action { chosen += 1; r.pen = 0; r.report(); r.stay(0.04); if case let .ink(c) = a { var s = InkSheet(); s.perform(c, time: 0); XCTAssertEqual(r.ink.color, s.color, "seed \(seed)"); XCTAssertEqual(r.ink.shape, s.shape); XCTAssertEqual(r.ink.tool, s.tool) } else { XCTAssertFalse(r.engine.drawing) } }
        }
        print("wheel states compared \(compared), choices \(chosen), group changes in the first ring \(switched), runs that stopped at a limit \(stopped) of 2500"); XCTAssertGreaterThan(switched, 300); XCTAssertGreaterThan(compared, 20000); XCTAssertGreaterThan(chosen, 200)
    }
}

final class DisconnectTests: XCTestCase {
    func testI15_disconnectInAStroke() {
        for mode in [nil, Action.straightLine, .fineArea] {
            let r = Rig.drawing(); for c in [InkCommand.marker, .blue, .thicker] { r.press(slot(.ink(c))) }; r.stroke(to: 1500, 1200); if let mode { r.down(slot(mode, hold: true)); r.stay(0.4) }; r.touch(); r.glide(to: 1900, 1900); let w = r.ink.width
            r.engine.disconnect(); XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.drawings, [true]); XCTAssertFalse(r.engine.inRange); XCTAssertEqual(r.guide, Guide()); XCTAssertEqual(r.pressed.last ?? [], []); XCTAssertEqual(r.strokes.count, 2); XCTAssertNil(r.strokes.first { $0.endedAt == nil }); XCTAssertFalse(r.engine.needsTick)
            XCTAssertEqual(r.ink.tool, .marker); XCTAssertEqual(r.ink.color, .blue); XCTAssertEqual(r.ink.width, w); let old = r.strokes; r.quiet(1); XCTAssertEqual(r.strokes, old); r.slots = []
            r.report(1000, 1000, raw: hover); r.stroke(to: 1500, 1700); XCTAssertEqual(r.strokes.count, 3); XCTAssertEqual(r.strokes[2].color, .blue); XCTAssertEqual(r.strokes[2].tool, .marker); assertNear(r.strokes[2].points.last?.at, r.here)
            for n in [2, 1, 0] { r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes.count, n, "the undo steps stay") }; r.assertQuiet(); r.check(finished: false)
        }
    }
    func testI15_disconnectKeepsTheShapeAndFading() {
        let r = Rig(tablet: [0: D]); r.report(2000, 2000); r.press(0); r.pen = 2; r.report(); let g = Wheel.groups.firstIndex { $0.title == "Shape" }!, i = Wheel.groups[g].items.firstIndex(of: .ink(.box))!; _ = r.choose(g, i); r.pen = 0; r.report(); r.stay(0.05); XCTAssertEqual(r.ink.shape, .box)
        r.engine.disconnect(); r.quiet(0.3); r.report(1000, 1000); r.touch(); let a = r.here; r.report(2000, 2900); let b = r.here; r.lift(); XCTAssertEqual(r.ink.shape, .box); XCTAssertNil(shapeError(r.strokes[0], .box, a, b))
        r.press(slot(.ink(.fading))); r.report(1500, 1500); r.stroke(to: 1800, 1500); r.engine.disconnect(); XCTAssertEqual(r.strokes.count, 2); XCTAssertTrue(r.engine.needsTick, "ink fades"); r.quiet(2); XCTAssertEqual(r.strokes.count, 1); XCTAssertFalse(r.engine.needsTick)
    }
    func testI15_disconnectWithKeysDown() {
        let r = Rig(tablet: [0: K(1), 1: .rightClick, 2: K(2)], hold: [2: K(3)], penButtons: [K(4), .none]); r.report(); r.pen = 1; r.report(); r.touch(); r.down(0); r.down(1); r.down(2); r.engine.disconnect(); r.check(); XCTAssertEqual(r.pressed.last, []); XCTAssertFalse(r.engine.needsTick); XCTAssertFalse(r.engine.drawing); XCTAssertEqual(r.drawings, [])
        let n = r.events.count; r.quiet(1); XCTAssertEqual(r.events.count, n); r.slots = []; r.pen = 0; r.report(2500); r.lift(); r.leave(); r.check()
    }
    func testI15_disconnectWithTheTipDown() {
        for on in [false, true] {
            let r = on ? Rig.drawing() : Rig(); r.report(1000, 1000); r.touch(); r.glide(to: 1300, 1300); r.engine.disconnect(); r.engine.disconnect(); let old = r.strokes; r.clear(); r.glide(to: 1800, 1800); XCTAssertEqual(r.draws, []); XCTAssertEqual(r.strokes, old); r.lift(); r.touch(); r.report(1900); r.lift()
            if on { XCTAssertEqual(r.strokes.count, 2); r.assertQuiet() } else { XCTAssertFalse(r.draws.isEmpty) }
        }
    }
    func testI15_disconnectThenButtonsWork() {
        let r = Rig.drawing(tablet: [1: K(5)]); r.stroke(to: 1500, 1500); r.engine.disconnect(); r.quiet(5); r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes, []); r.press(slot(.ink(.redo))); XCTAssertEqual(r.strokes.count, 1); r.press(slot(D)); XCTAssertEqual(r.drawings, [true, false]); r.assertQuiet(); r.press(1); XCTAssertEqual(r.events.filter(\.isKey).count, 2)
    }
}
