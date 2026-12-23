import XCTest
import G12Core

/// Rules 23-25 and 27, written again from the text.
struct WheelModel {
    let center: CGPoint, start: Double; var armed: Bool, group: Int?, item: Int?, open = false, since = 0.0, visible = false
    /// False close to a limit, where rounding decides.
    var sure = true, showSure = true
    init(at p: CGPoint, time: Double, screen: CGRect) {
        let b = screen.insetBy(dx: Wheel.outer, dy: Wheel.outer); center = P(min(max(p.x, b.minX), b.maxX), min(max(p.y, b.minY), b.maxY)); start = time
        armed = hypot(p.x - center.x, p.y - center.y) <= Wheel.inner; move(p, time)
    }
    static func turn(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }
    static func nearest(_ v: Double, _ all: [Double]) -> (Int, Double, Double) { let s = all.enumerated().map { ($0.offset, turn(v, $0.element)) }.sorted { $0.1 < $1.1 }; return (s[0].0, s[0].1, s.count > 1 ? s[1].1 : 360) }
    mutating func move(_ p: CGPoint, _ t: Double) {
        sure = true; visible = visible || t - start >= Wheel.showTime; showSure = abs(t - start - Wheel.showTime) > 0.001
        let d = hypot(p.x - center.x, p.y - center.y), v = atan2(p.x - center.x, center.y - p.y) * 180 / .pi + 360
        if abs(d - Wheel.deadZone) < 0.1 || abs(d - Wheel.inner) < 0.1 { sure = false }
        if d <= Wheel.inner { armed = true }; guard armed else { return }
        if d < Wheel.deadZone { group = nil; item = nil; open = false; return }
        if !open {
            let n = Self.nearest(v, Wheel.groups.indices.map { Wheel.angle(group: $0) }); if n.2 - n.1 < 0.2 { sure = false }
            // The time was over between two reports, and this report is already in another group: both results are correct.
            if n.0 != group { if group != nil, t - since >= Wheel.dwellTime - 0.001 { sure = false }; group = n.0; since = t }
            if d >= Wheel.inner || t - since >= Wheel.dwellTime { open = true }; if abs(t - since - Wheel.dwellTime) < 0.001 { sure = false }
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
        XCTAssertEqual(items.count, want.count); XCTAssertEqual(Set(items), Set(want)); XCTAssertEqual([Wheel.deadZone, Wheel.inner, Wheel.outer, Wheel.showTime, Wheel.dwellTime], [24, 76, 150, 0.12, 0.25])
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
            for v in stride(from: 0.0, to: 360, by: 30) { go(r, v, 100); XCTAssertEqual(r.wheel?.group, g, "the group stays"); go(r, v, 40); XCTAssertEqual(r.wheel?.group, g); XCTAssertNil(r.wheel?.item) }
            go(r, 0, 5); go(r, Wheel.angle(group: h), 100); XCTAssertEqual(r.wheel?.group, h); close(r)
        } }
    }
    func testI24_groupChangesBeforeItOpens() {
        let r = rig(); open(r); for g in [0, 1, 2, 3, 4, 0] { go(r, Wheel.angle(group: g), 50); r.stay(0.15); XCTAssertEqual(r.wheel?.group, g); XCTAssertFalse(r.wheel!.isOpen, "the time starts again") }; r.stay(0.15); XCTAssertTrue(r.wheel!.isOpen); close(r)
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
        var compared = 0, chosen = 0
        for seed in 1...2500 as ClosedRange<UInt64> {
            var g = Gen(seed: seed); let edge = g.int(3) == 0
            let r = rig(edge ? g.int(4096) : 1000 + g.int(2000), edge ? g.int(300) : 1000 + g.int(2000)); r.pen = 2; r.report(); guard r.wheel != nil else { return XCTFail("seed \(seed): no wheel") }
            var m = WheelModel(at: r.here, time: r.t, screen: Self.area), log = "", hard = !m.sure
            func compare() -> String? {
                hard = hard || !m.sure; if hard { return nil }; compared += 1; guard let w = r.wheel else { return "closed" }
                if w.group != m.group || w.item != m.item || w.isOpen != m.open || (m.showSure && w.isVisible != m.visible) || w.action != m.action || hypot(w.center.x - m.center.x, w.center.y - m.center.y) > 0.01 { return "group \(String(describing: w.group)) item \(String(describing: w.item)) open \(w.isOpen) visible \(w.isVisible) center \(w.center), expected \(m)" }
                return nil
            }
            if let e = compare() { return XCTFail("seed \(seed) at the press: \(e)") }
            var x = Double(r.x), y = Double(r.y)
            for _ in 0..<40 {
                if g.int(3) == 0 { for _ in 0..<g.int(20) { r.report(); m.move(r.here, r.t); hard = hard || !m.sure } } else {
                    for _ in 0..<20 {       // not close to a limit
                        let v = Double(g.int(3600)) * .pi / 1800, d = [10, 40, 60, 100, 200][g.int(5)]; x = min(4095, max(0, m.center.x + Double(d) * sin(v))); y = min(4095, max(0, m.center.y - Double(d) * cos(v)))
                        var t = m; t.move(r.engine.mapping.point(x: Int(x), y: Int(y)), r.t + 0.006); if t.sure { break }
                    }
                    r.report(Int(x), Int(y)); m.move(r.here, r.t)
                }
                log += "\(r.t) \(r.here)\n"; if let e = compare() { return XCTFail("seed \(seed): \(e)\n\(log)") }; if hard { break }
            }
            if !hard, let a = m.action { chosen += 1; r.pen = 0; r.report(); r.stay(0.04); if case let .ink(c) = a { var s = InkSheet(); s.perform(c, time: 0); XCTAssertEqual(r.ink.color, s.color, "seed \(seed)"); XCTAssertEqual(r.ink.shape, s.shape); XCTAssertEqual(r.ink.tool, s.tool) } else { XCTAssertFalse(r.engine.drawing) } }
        }
        print("wheel states compared \(compared), choices \(chosen)"); XCTAssertGreaterThan(compared, 20000); XCTAssertGreaterThan(chosen, 200)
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
