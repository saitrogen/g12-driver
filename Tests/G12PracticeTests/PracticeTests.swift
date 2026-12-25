import XCTest
import G12Core

// docs/practice.md, rules 1 to 18, with hand-made events.

/// A `Practice` with a clock, a sheet and hand-made events. Points given here are page points.
private struct Page {
    var p: Practice, t = 100.0, sheet = InkSheet()
    let origin: CGPoint
    init(_ goals: [Practice.Goal], origin: P = .zero) { p = Practice(goals); p.origin = origin; self.origin = origin }
    var done: Int { p.done }
    var hint: Practice.Hint? { p.hint }
    func s(_ q: P) -> P { P(x: q.x + origin.x, y: q.y + origin.y) }
    mutating func saw(_ e: Practice.Event, after: Double = 0.01) { t += after; p.saw(e, at: t) }
    mutating func pen(_ phase: Practice.Phase, _ q: P, _ pr: Double = 0.5) { saw(.pen(phase, s(q), pressure: phase == .up || phase == .hover ? 0 : pr)) }
    mutating func stroke(_ a: P, _ b: P, pressures: [Double] = Array(repeating: 0.5, count: 20)) {
        let n = pressures.count
        for i in 0..<n {
            let f = Double(i) / Double(n - 1)
            pen(i == 0 ? .down : .move, P(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), pressures[i])
        }
        pen(.up, b)
    }
    mutating func tap(_ q: P) { pen(.down, q); pen(.up, q) }
    mutating func press(_ slot: Int) { saw(.pressed([slot])); saw(.pressed([])) }
    mutating func drawing(_ on: Bool) { saw(.drawing(on)); if on { sheet = InkSheet(); saw(.ink(sheet)) } }
    mutating func ink(_ f: (inout InkSheet) -> Void) { f(&sheet); saw(.ink(sheet)) }
    mutating func perform(_ c: InkCommand) { ink { $0.perform(c, time: 0) } }
    /// A stroke on the sheet through these places, with the events that the engine sends.
    mutating func draw(_ path: [P], snap: Bool = false) {
        let first = s(path[0]), now = t
        ink { $0.begin(at: first, pressure: 0.5, time: now) }
        for (a, b) in zip(path, path.dropFirst()) {
            for i in 1...12 { let f = Double(i) / 12, q = s(P(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)); ink { $0.move(to: q, pressure: 0.5) } }
        }
        if snap { t += 0.6; ink { XCTAssertTrue($0.snap(), "the rough shape snaps") } }
        let end = t; ink { $0.end(time: end) }
    }
    mutating func line(from a: P, to b: P) {
        var g = Guide(); g.from = s(a); g.to = s(b); saw(.guide(g)); draw([a, b]); saw(.guide(Guide()))
    }
    mutating func area(_ on: Bool) { var g = Guide(); if on { g.area = CGRect(x: 0, y: 0, width: 500, height: 400) }; saw(.guide(g)) }
    func wheel() -> Wheel { Wheel(at: P(x: 800, y: 500), in: CGRect(x: 0, y: 0, width: 1600, height: 1000), time: t) }
}

private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
private func circlePath(_ c: P, _ r: Double) -> [P] { (0...24).map { let a = Double($0) / 24 * 2 * .pi; return P(x: c.x + r * cos(a), y: c.y + r * sin(a)) } }
private func boxPath(_ r: CGRect) -> [P] { [P(x: r.minX, y: r.minY), P(x: r.maxX, y: r.minY + 3), P(x: r.maxX - 3, y: r.maxY), P(x: r.minX + 2, y: r.maxY - 2), P(x: r.minX, y: r.minY + 2)] }
private func arrowPath(_ a: P, tip: P) -> [P] {
    let l = hypot(tip.x - a.x, tip.y - a.y), u = (x: (tip.x - a.x) / l, y: (tip.y - a.y) / l), h = 45.0
    func side(_ s: Double) -> P { P(x: tip.x - h * (u.x * 0.85 - s * u.y * 0.53), y: tip.y - h * (u.y * 0.85 + s * u.x * 0.53)) }
    return [a, tip, side(1), tip, side(-1)]
}

private let b3 = Btn(3, holds: false), b4holds = Btn(4, holds: true)

final class PracticeTests: XCTestCase {
    // MARK: 1 to 3

    func testR1_orderAndOnce() {
        var p = Page([.ready, .press(2), .press(5)])
        XCTAssertEqual(p.done, 0); XCTAssertEqual(p.p.goal, .ready); XCTAssertEqual(p.p.goals.count, 3); XCTAssertNil(p.hint); XCTAssertTrue(p.p.hits.isEmpty)
        p.press(2); p.press(5); XCTAssertEqual(p.done, 0, "only the current goal can be ticked")
        p.saw(.ready); XCTAssertEqual(p.done, 1); XCTAssertEqual(p.p.goal, .press(2))
        p.press(2); XCTAssertEqual(p.done, 2); p.press(2); p.saw(.ready); XCTAssertEqual(p.done, 2)
        p.press(5); XCTAssertEqual(p.done, 3); XCTAssertNil(p.p.goal)
    }
    func testR1_afterTheLastNoEventChangesAnything() {
        var p = Page([.press(2)]); p.press(2); XCTAssertNil(p.p.goal)
        var s = InkSheet(); s.begin(at: .zero, pressure: 1, time: 0); s.end(time: 0)
        var g = Guide(); g.area = rect(0, 0, 5, 5)
        let events: [Practice.Event] = [.ready, .pen(.down, .zero, pressure: 1), .pen(.up, .zero, pressure: 0), .pressed([3]), .pressed([]), .guide(g), .drawing(true), .drawing(false), .ink(s), .wheel(p.wheel()), .wheel(nil)]
        for e in events { p.saw(e); XCTAssertEqual(p.done, 1); XCTAssertNil(p.p.goal); XCTAssertNil(p.hint, "\(e)"); XCTAssertTrue(p.p.hits.isEmpty) }
    }
    func testR2_tickRemovesHintAndHits() {
        var p = Page([.tap([P(x: 100, y: 100), P(x: 300, y: 100)]), .press(1)])
        p.tap(P(x: 700, y: 700)); XCTAssertEqual(p.hint, .missed)
        p.tap(P(x: 100, y: 100)); XCTAssertEqual(p.p.hits, [0]); p.tap(P(x: 300, y: 100))
        XCTAssertEqual(p.done, 1, "a hint never blocks a step"); XCTAssertNil(p.hint); XCTAssertTrue(p.p.hits.isEmpty)
    }
    func testR2_newHintTakesThePlace() {
        var p = Page([.pressure])
        p.stroke(P(x: 0, y: 0), P(x: 50, y: 0)); XCTAssertEqual(p.hint, .tooShort)
        p.stroke(P(x: 0, y: 0), P(x: 300, y: 0), pressures: Array(repeating: 0.8, count: 40)); XCTAssertEqual(p.hint, .startLighter)
    }
    func testR3_startAndEndAreTickedFromTheState() {
        var p = Page([.ready, .start(b3)]); p.saw(.drawing(true)); XCTAssertEqual(p.done, 0); p.saw(.ready); XCTAssertEqual(p.done, 2, "start while drawing is on")
        var q = Page([.ready, .end(b3)]); q.saw(.ready); XCTAssertEqual(q.done, 2, "end while drawing is off")
        var r = Page([.start(b3), .end(b3)]); r.drawing(true); XCTAssertEqual(r.done, 1, "end is not ticked while drawing is on"); r.drawing(false); XCTAssertEqual(r.done, 2)
    }
    func testR3_readyAfterAnEarlierReady() {
        var p = Page([.hover, .ready]); p.saw(.ready); XCTAssertEqual(p.done, 0); p.pen(.hover, .zero); XCTAssertEqual(p.done, 2)
    }
    func testR3_colorThatTheSheetHas() {
        var p = Page([.press(9), .color(.blue, b3)]); p.drawing(true); p.perform(.blue); XCTAssertEqual(p.done, 0); p.press(9); XCTAssertEqual(p.done, 2)
    }
    func testR3_otherGoalsNeedANewAction() {
        var p = Page([.ready, .press(3)]); p.saw(.pressed([3])); p.saw(.ready); XCTAssertEqual(p.done, 1); p.saw(.pressed([3])); XCTAssertEqual(p.done, 1, "the button did not go down again"); p.saw(.pressed([])); p.saw(.pressed([3])); XCTAssertEqual(p.done, 2)
        var q = Page([.ready, .penButton]); q.saw(.pressed([101])); q.saw(.ready); XCTAssertEqual(q.done, 1)
        var r = Page([.ready, .fine(b4holds)]); r.area(true); r.saw(.ready); XCTAssertEqual(r.done, 1)
        var s = Page([.press(9), .along(P(x: 0, y: 0), P(x: 100, y: 0))]); s.drawing(true); s.draw([P(x: 0, y: 0), P(x: 100, y: 0)]); s.press(9); s.saw(.ink(s.sheet)); XCTAssertEqual(s.done, 1, "an old stroke does not count")
    }

    // MARK: 4 to 8

    func testR4_readyAndHover() {
        var p = Page([.ready, .hover]); p.pen(.hover, .zero); XCTAssertEqual(p.done, 0); p.saw(.ready); XCTAssertEqual(p.done, 1); p.saw(.ready); XCTAssertEqual(p.done, 1)
        p.pen(.hover, P(x: 5, y: 5)); XCTAssertEqual(p.done, 2)
        for phase in [Practice.Phase.down, .move, .up] { var q = Page([.hover]); q.pen(phase, .zero); XCTAssertEqual(q.done, 1, "\(phase)") }
    }
    func testR5_tapLimits() {
        for o in [P.zero, P(x: 640, y: 210)] {
            let a = P(x: 100, y: 100), b = P(x: 400, y: 100)
            var p = Page([.tap([a, b])], origin: o)
            p.pen(.down, P(x: 126.1, y: 100)); XCTAssertNil(p.hint, "missed comes at the up"); p.pen(.up, a); XCTAssertEqual(p.hint, .missed); XCTAssertEqual(p.p.hits, [])
            p.pen(.down, P(x: 118.5, y: 118.5)); p.pen(.up, a); XCTAssertEqual(p.p.hits, [], "26.2 away")
            p.pen(.down, P(x: 400, y: 125.9)); XCTAssertEqual(p.p.hits, [], "not before the up"); p.pen(.up, P(x: 600, y: 600)); XCTAssertEqual(p.p.hits, [1])
            p.tap(b); XCTAssertEqual(p.hint, .missed, "a dot that was hit is no dot any more"); XCTAssertEqual(p.p.hits, [1]); XCTAssertEqual(p.done, 0)
            p.tap(P(x: 118, y: 118)); XCTAssertEqual(p.done, 1, "25.5 away"); XCTAssertEqual(p.p.hits, [])
        }
    }
    private func pressure(_ length: Double, first: Double, high: Double) -> Page {
        var p = Page([.pressure], origin: P(x: 300, y: 200))
        p.stroke(P(x: 10, y: 10), P(x: 10 + length, y: 10), pressures: Array(repeating: first, count: 12) + Array(repeating: (first + high) / 2, count: 20) + Array(repeating: high, count: 8))
        return p
    }
    func testR6_pressure() {
        let cases: [(Double, Double, Double, Practice.Hint?)] = [(151, 0.345, 0.605, nil), (149, 0.2, 0.9, .tooShort), (200, 0.355, 0.9, .startLighter), (200, 0.2, 0.595, .pressHarder),
                                                                 (100, 0.5, 0.55, .tooShort), (200, 0.5, 0.55, .startLighter)]
        for (length, first, high, hint) in cases {
            let p = pressure(length, first: first, high: high)
            XCTAssertEqual(p.done, hint == nil ? 1 : 0, "\(length) \(first) \(high)"); XCTAssertEqual(p.hint, hint, "\(length) \(first) \(high)")
        }
    }
    func testR6_onlyTheFirstQuarterMustBeLight() {
        var p = Page([.pressure])
        p.stroke(.zero, P(x: 200, y: 0), pressures: Array(repeating: 0.1, count: 5) + Array(repeating: 0.5, count: 5) + Array(repeating: 0.9, count: 30)); XCTAssertEqual(p.done, 1, "mean of the first quarter is 0.3")
    }
    func testR7_penButtonAndPress() {
        for s in [101, 102] { var p = Page([.penButton]); p.press(3); XCTAssertEqual(p.done, 0); XCTAssertNil(p.hint); p.saw(.pressed([s])); XCTAssertEqual(p.done, 1) }
        for s in [0, 11, 101, 102] { var p = Page([.press(s)]); p.saw(.pressed([s])); XCTAssertEqual(p.done, 1, "\(s)"); XCTAssertNil(p.hint) }
    }
    func testR8_fine() {
        var p = Page([.fine(b4holds)]); p.area(false); XCTAssertEqual(p.done, 0); p.area(true); XCTAssertEqual(p.done, 1)
    }
    func testR8_writeLimits() {
        for o in [P.zero, P(x: 640, y: 210)] {
            let box = rect(100, 100, 300, 200)
            var p = Page([.write(box)], origin: o)
            p.stroke(P(x: 120, y: 150), P(x: 320, y: 150)); XCTAssertEqual(p.done, 0); XCTAssertEqual(p.hint, .needsButton)
            p.area(true); p.stroke(P(x: 120, y: 500), P(x: 320, y: 500)); XCTAssertEqual(p.hint, .missed); XCTAssertEqual(p.done, 0)
            p.stroke(P(x: 120, y: 150), P(x: 219, y: 150)); XCTAssertEqual(p.done, 0, "99 points")
            var q = Page([.write(box)], origin: o); q.area(true); q.stroke(P(x: 120, y: 150), P(x: 221, y: 150)); XCTAssertEqual(q.done, 1, "101 points"); XCTAssertNil(q.hint)
        }
    }
    func testR8_writeInMoreStrokesAndOnlyInside() {
        let box = rect(100, 100, 300, 200)
        var p = Page([.write(box)]); p.area(true)
        p.stroke(P(x: 120, y: 150), P(x: 180, y: 150)); XCTAssertEqual(p.done, 0); XCTAssertNil(p.hint, "this stroke is a part")
        p.stroke(P(x: 120, y: 200), P(x: 165, y: 200)); XCTAssertEqual(p.done, 1, "60 + 45")
        var q = Page([.write(box)]); q.area(true); q.stroke(P(x: 20, y: 150), P(x: 160, y: 150), pressures: Array(repeating: 0.5, count: 141)); XCTAssertEqual(q.done, 0, "only 60 of 140 points are inside")
        var r = Page([.write(box)]); r.area(true); r.pen(.down, P(x: 120, y: 150)); for x in 1...30 { r.pen(.move, P(x: 120 + Double(x) * 5, y: 150)) }; XCTAssertEqual(r.done, 0, "ticked at an up"); r.pen(.up, P(x: 270, y: 150)); XCTAssertEqual(r.done, 1)
    }

    // MARK: 9 to 11

    func testR9_wrongButton() {
        let goals: [Practice.Goal] = [.press(3), .fine(b3), .start(b3), .color(.blue, b3), .undo(b3), .end(b3)]
        for g in goals { for s in [0, 11] {
            var p = Page([g]); var before = 0
            switch g {
            case .end: p = Page([.start(b3), g]); p.drawing(true); before = 1      // alone it is ticked at once: drawing is off
            case .color: p.drawing(true)
            case .undo: p.drawing(true); p.draw([.zero, P(x: 100, y: 0)])
            default: break
            }
            p.saw(.pressed([s])); XCTAssertEqual(p.hint, .wrongButton(s), "\(g)"); XCTAssertEqual(p.done, before); p.saw(.pressed([]))
            p.saw(.pressed([101])); XCTAssertEqual(p.hint, .wrongButton(s), "a pen button is no tablet button, \(g)")
        } }
    }
    func testR9_noWrongButtonWhileDrawingMustStartAgain() {
        for g in [Practice.Goal.color(.blue, b3), .undo(b3)] {
            var p = Page([g]); p.drawing(true); p.drawing(false); XCTAssertEqual(p.hint, .startDrawing)
            p.press(0); XCTAssertEqual(p.hint, .startDrawing, "the button that starts drawing is not wrong, \(g)")
            p.drawing(true); XCTAssertNil(p.hint); p.press(0); XCTAssertEqual(p.hint, .wrongButton(0), "drawing is on again, \(g)")
        }
    }
    func testR9_holdLonger() {
        for g in [Practice.Goal.fine(b4holds), .start(b4holds)] {
            var p = Page([g]); p.saw(.pressed([4])); p.saw(.pressed([]), after: 0.29); XCTAssertEqual(p.hint, .holdLonger, "\(g)"); XCTAssertEqual(p.done, 0)
            var q = Page([g]); q.saw(.pressed([4])); q.saw(.pressed([]), after: 0.31); XCTAssertNil(q.hint, "\(g)")
        }
        for g in [Practice.Goal.fine(b3), .start(b3)] { var p = Page([g]); p.press(3); XCTAssertNil(p.hint, "it does not hold, \(g)") }
        var p = Page([.fine(b4holds)]); p.saw(.pressed([4])); p.area(true); p.saw(.pressed([])); XCTAssertNil(p.hint, "the goal was reached"); XCTAssertEqual(p.done, 1)
    }
    func testR10_startAndEnd() {
        var p = Page([.start(b3), .end(b3)]); p.saw(.pressed([3])); XCTAssertEqual(p.done, 0); p.drawing(true); XCTAssertEqual(p.done, 1); p.saw(.pressed([])); XCTAssertNil(p.hint); p.drawing(false); XCTAssertEqual(p.done, 2)
    }
    private var needDrawing: [Practice.Goal] {
        [.along(.zero, P(x: 100, y: 0)), .color(.blue, b3), .undo(b3), .straight(.zero, P(x: 100, y: 0)), .choose(.ink(.blue), Btn(102, holds: true)), .cancel(Btn(102, holds: true)), .shape(.line, rect(0, 0, 100, 100))]
    }
    func testR11_needsDrawing() {
        for g in needDrawing {
            var p = Page([g]); p.pen(.hover, .zero); XCTAssertNil(p.hint); p.pen(.down, .zero); XCTAssertEqual(p.hint, .startDrawing, "pen down, \(g)")
            p.pen(.up, .zero); p.saw(.drawing(true)); XCTAssertNil(p.hint, "gone when drawing is on, \(g)")
            p.saw(.drawing(false)); XCTAssertEqual(p.hint, .startDrawing, "drawing goes off, \(g)"); XCTAssertEqual(p.done, 0); p.saw(.drawing(true)); XCTAssertNil(p.hint)
        }
        var q = Page([.press(1), .along(.zero, P(x: 100, y: 0))]); q.drawing(true); q.press(1); q.drawing(false); XCTAssertEqual(q.done, 1, "finished steps stay ticked"); XCTAssertEqual(q.hint, .startDrawing)
    }

    // MARK: 12 to 15

    func testR12_aStrokeCountsAtTheEndAndOnce() {
        let a = P(x: 100, y: 100), b = P(x: 300, y: 100)
        var p = Page([.along(a, b), .along(a, b)]); p.drawing(true)
        p.ink { $0.begin(at: a, pressure: 0.5, time: 0) }; for i in 1...20 { p.ink { $0.move(to: P(x: 100 + 10 * Double(i), y: 100), pressure: 0.5) } }
        XCTAssertEqual(p.done, 0, "not ended"); XCTAssertNil(p.hint)
        p.ink { $0.end(time: 1) }; XCTAssertEqual(p.done, 1); p.saw(.ink(p.sheet)); p.perform(.blue); XCTAssertEqual(p.done, 1, "once")
        p.draw([a, b]); XCTAssertEqual(p.done, 2)
    }
    func testR12_theEraserMakesNoStrokes() {
        var p = Page([.press(1), .along(P(x: 0, y: 0), P(x: 100, y: 0))]); p.drawing(true); p.perform(.eraser); p.press(1); p.draw([.zero, P(x: 100, y: 0)]); XCTAssertEqual(p.done, 1); XCTAssertNil(p.hint)
    }
    func testR13_along() {
        for o in [P.zero, P(x: 640, y: 210)] {
            let a = P(x: 100, y: 100), b = P(x: 500, y: 100)
            let cases: [(P, P, Bool)] = [(a, P(x: 384, y: 100), true), (a, P(x: 376, y: 100), false), (b, a, true), (P(x: 100, y: 124), P(x: 500, y: 124), true),
                                         (P(x: 100, y: 126), P(x: 500, y: 126), false), (P(x: 100, y: 74), P(x: 500, y: 74), false), (P(x: 160, y: 100), P(x: 450, y: 100), true)]
            for (from, to, ok) in cases {
                var p = Page([.along(a, b)], origin: o); p.drawing(true); p.draw([from, to])
                XCTAssertEqual(p.done, ok ? 1 : 0, "\(from) \(to) origin \(o)"); XCTAssertEqual(p.hint, ok ? nil : .missed, "\(from) \(to)")
            }
        }
    }
    func testR13_alongOnASlant() {
        var p = Page([.along(P(x: 0, y: 0), P(x: 300, y: 400))]); p.drawing(true); p.draw([P(x: 0, y: 0), P(x: 400, y: 300)]); XCTAssertEqual(p.hint, .missed); p.draw([P(x: 15, y: 20), P(x: 270, y: 360)]); XCTAssertEqual(p.done, 1)
    }
    func testR14_color() {
        var p = Page([.color(.blue, b3)]); p.drawing(true); p.perform(.green); XCTAssertEqual(p.done, 0); p.perform(.blue); XCTAssertEqual(p.done, 1)
    }
    func testR14_undo() {
        var p = Page([.undo(b3)]); p.drawing(true); XCTAssertEqual(p.done, 0); p.saw(.pressed([3])); XCTAssertEqual(p.hint, .drawFirst); p.saw(.pressed([]))
        p.draw([.zero, P(x: 100, y: 0)]); XCTAssertEqual(p.done, 0); p.saw(.pressed([3])); p.perform(.undo); XCTAssertEqual(p.done, 1); XCTAssertNil(p.hint)
    }
    func testR14_theEraserIsNoUndo() {
        var p = Page([.undo(b3)]); p.drawing(true); p.draw([.zero, P(x: 100, y: 0)]); p.perform(.eraser)
        p.ink { $0.begin(at: P(x: 50, y: -30), pressure: 0.5, time: 0) }; p.ink { $0.move(to: P(x: 50, y: 30), pressure: 0.5) }; XCTAssertEqual(p.sheet.strokes.count, 0); p.ink { $0.end(time: 1) }
        XCTAssertEqual(p.done, 0)
    }
    func testR15_straight() {
        for o in [P.zero, P(x: 640, y: 210)] {
            let a = P(x: 100, y: 100), b = P(x: 500, y: 300)
            let cases: [(P, P, Bool)] = [(a, b, true), (b, a, true), (P(x: 125.9, y: 100), P(x: 500, y: 274.1), true), (P(x: 126.1, y: 100), b, false), (a, P(x: 500, y: 326.1), false), (a, P(x: 300, y: 200), false)]
            for (from, to, ok) in cases {
                var p = Page([.straight(a, b)], origin: o); p.drawing(true); p.line(from: from, to: to)
                XCTAssertEqual(p.done, ok ? 1 : 0, "\(from) \(to) origin \(o)"); XCTAssertEqual(p.hint, ok ? nil : .missed, "\(from) \(to)")
            }
            var p = Page([.straight(a, b)], origin: o); p.drawing(true); p.draw([a, b]); XCTAssertEqual(p.hint, .needsButton); XCTAssertEqual(p.done, 0)
            p.line(from: a, to: P(x: 100, y: 300)); XCTAssertEqual(p.hint, .missed); p.draw([a, b]); XCTAssertEqual(p.hint, .needsButton, "an earlier line guide does not count for this stroke"); XCTAssertEqual(p.done, 0)
        }
    }

    // MARK: 16 and 17 (a fresh `Wheel` has no group; the others are tested with the engine)

    private let w = Btn(102, holds: true)
    func testR16_17_noGroupAndPenLeft() {
        let cases: [(Practice.Goal, Practice.Hint)] = [(.choose(.ink(.blue), w), .nothingChosen), (.cancel(w), .goOutFirst)]
        for (goal, hint) in cases {
            var p = Page([goal]); p.drawing(true); p.saw(.pressed([102])); p.saw(.wheel(p.wheel())); XCTAssertNil(p.hint); p.saw(.pressed([])); p.saw(.wheel(nil)); XCTAssertEqual(p.hint, hint); XCTAssertEqual(p.done, 0)
            p.saw(.pressed([102])); p.saw(.wheel(p.wheel())); p.saw(.wheel(nil)); XCTAssertEqual(p.hint, .penLeft, "closed while the button is down"); XCTAssertEqual(p.done, 0)
        }
    }

    // MARK: 18

    private func shaped(_ kind: Practice.Shape, _ target: CGRect, _ path: [P], o: P = P(x: 640, y: 210), snap: Bool = true) -> Page {
        var p = Page([.shape(kind, target)], origin: o); p.drawing(true); p.draw(path, snap: snap); return p
    }
    private func check(_ p: Page, _ hint: Practice.Hint?, _ msg: String = "", line: UInt = #line) {
        XCTAssertEqual(p.done, hint == nil ? 1 : 0, msg, line: line); XCTAssertEqual(p.hint, hint, msg, line: line)
    }
    func testR18_boxAndCircle() {
        let t = rect(200, 200, 200, 200)
        for o in [P.zero, P(x: 640, y: 210)] {
            check(shaped(.box, t, boxPath(t), o: o), nil, "same box")
            check(shaped(.box, t, boxPath(rect(216, 216, 168, 168)), o: o), nil, "84%")
            check(shaped(.box, t, boxPath(rect(228, 228, 144, 144)), o: o), .missed, "72%")
            check(shaped(.box, t, boxPath(rect(500, 200, 200, 200)), o: o), .missed, "center outside")
            check(shaped(.box, t, boxPath(rect(230, 200, 200, 200)), o: o), nil, "to one side, still around 85%")
            check(shaped(.circle, t, circlePath(P(x: 300, y: 300), 100), o: o), nil, "circle")
            check(shaped(.circle, t, circlePath(P(x: 300, y: 300), 70), o: o), .missed, "70%")
            check(shaped(.circle, t, circlePath(P(x: 440, y: 300), 100), o: o), .missed, "center outside")
        }
        let wide = rect(200, 200, 300, 150)
        check(shaped(.box, wide, boxPath(rect(200, 200, 300, 100))), .missed, "high enough is needed too")
    }
    func testR18_arrow() {
        let t = rect(400, 300, 100, 100)      // center (450, 350)
        for o in [P.zero, P(x: 640, y: 210)] {
            check(shaped(.arrow, t, arrowPath(P(x: 100, y: 350), tip: P(x: 450, y: 350)), o: o), nil, "tip at the center")
            check(shaped(.arrow, t, arrowPath(P(x: 100, y: 350), tip: P(x: 410, y: 350)), o: o), nil, "40 away")
            check(shaped(.arrow, t, arrowPath(P(x: 100, y: 350), tip: P(x: 400, y: 350)), o: o), .missed, "50 away")
            check(shaped(.arrow, t, arrowPath(P(x: 450, y: 350), tip: P(x: 100, y: 350)), o: o), .missed, "the tail is at the center")
        }
    }
    func testR18_lineAnywhere() { check(shaped(.line, rect(0, 0, 10, 10), [P(x: 500, y: 500), P(x: 700, y: 640)]), nil) }
    func testR18_notCleanAndOtherShape() {
        let t = rect(200, 200, 200, 200)
        check(shaped(.box, t, boxPath(t), snap: false), .holdStill)
        check(shaped(.line, t, [P(x: 200, y: 200), P(x: 400, y: 300)], snap: false), .holdStill)
        check(shaped(.box, t, circlePath(P(x: 300, y: 300), 100)), .otherShape(.circle), "the hint names the shape that was made")
        check(shaped(.circle, t, boxPath(t)), .otherShape(.box), "the hint names the shape that was made")
        check(shaped(.arrow, t, [P(x: 200, y: 200), P(x: 400, y: 300)]), .otherShape(.line))
    }
    func testR18_aChosenShapeIsNotHoldingStill() {
        var p = Page([.shape(.box, rect(200, 200, 200, 200))]); p.drawing(true); p.perform(.box); p.draw([P(x: 200, y: 200), P(x: 400, y: 400)]); XCTAssertEqual(p.done, 0)
    }
}
