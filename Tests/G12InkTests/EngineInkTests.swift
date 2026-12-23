import XCTest
import G12Core

// Tests for rules 10-17 of docs/ink.md (the engine).

let D = Action.drawOnScreen
/// True for what the app may get while drawing.
func allowed(_ e: Ev) -> Bool {
    switch e {
    case .prox: return true
    case let .move(_, h, p, _): return h == nil && p == 0
    default: return false
    }
}
func slot(_ a: Action, hold: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> Int {
    let i = (hold ? Settings.inkSet.holdButtons : Settings.inkSet.tabletButtons).firstIndex(of: a)
    if i == nil { XCTFail("inkSet has no \(a)", file: file, line: line) }
    return i ?? 0
}
extension Rig {
    func assertQuiet(_ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
        if let e = events.first(where: { !allowed($0) }) { XCTFail("the app got \(e) \(msg)\n\(dump)", file: file, line: line) }
    }
    /// Draws one stroke from here.
    func stroke(to x: Int, _ y: Int) { touch(); glide(to: x, y); lift() }
    static func drawing(tablet: [Int: Action] = [:], hold: [Int: Action] = [:], change: (inout Settings) -> Void = { _ in }) -> Rig {
        var t = tablet; t[0] = D
        let r = Rig(tablet: t, hold: hold, penButtons: [.rightClick, K(77)], change: change)
        r.report(1000, 1000); r.press(0); r.quiet(0.05); XCTAssertTrue(r.engine.drawing); r.report(1010, 1000); r.report(1000, 1000); r.clear(); return r
    }
}

final class EngineInkTests: XCTestCase {
    func testI10_onAndOff() {
        let r = Rig(tablet: [0: D]); XCTAssertFalse(r.engine.drawing)
        r.press(0); XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.drawings, [true]); r.quiet(1); r.press(slot(D)); XCTAssertFalse(r.engine.drawing); XCTAssertEqual(r.drawings, [true, false])
        r.press(0); r.engine.stopDrawing(); r.engine.stopDrawing(); r.engine.reset(); XCTAssertEqual(r.drawings, [true, false, true, false])
        r.assertQuiet()
    }
    func testI10_stopWhenOffDoesNothing() { let r = Rig(); r.engine.stopDrawing(); r.engine.reset(); XCTAssertEqual(r.drawings, []) }
    /// Each button, short or by hold, kept down a long time: one change only.
    func testI10_theStartButtonDoesNothingElse() {
        for s in 0..<12 { for hold in [false, true] { for near in [false, true] {
            let r = hold ? Rig(tablet: [s: K(1)], hold: [s: D]) : Rig(tablet: [s: D])
            if near { r.report() }; r.down(s); if near { r.stay(1.2) } else { r.quiet(1.2) }; r.up(s); r.quiet(0.5)
            XCTAssertEqual(r.drawings, [true], "button \(s) hold \(hold)"); XCTAssertEqual(r.actions.map(\.1), [D]); r.assertQuiet(); XCTAssertEqual(r.strokes, [])
        } } }
    }
    func testI10_startedByAPenButton() {
        let r = Rig(penButtons: [D, .none]); r.report(); r.pen = 1; r.report(); r.stay(0.5); r.pen = 0; r.report(); XCTAssertEqual(r.drawings, [true]); r.assertQuiet()
    }
    /// Every inkSet button that ends drawing, kept down a long time, does nothing in the app.
    func testI10_theEndButtonDoesNothingElse() {
        let set = Settings.inkSet
        for s in 0..<12 { for hold in [false, true] where (hold ? set.holdButtons : set.tabletButtons)[s] == D {
            let app = Dictionary(uniqueKeysWithValues: (1..<12).map { ($0, K(UInt16($0))) }), appHold = Dictionary(uniqueKeysWithValues: (1..<12).map { ($0, K(UInt16($0 + 20))) })
            let r = Rig.drawing(tablet: app, hold: appHold)
            r.down(s); r.stay(1.2); r.up(s); r.stay(0.5)
            XCTAssertEqual(r.drawings, [true, false], "button \(s)"); r.assertQuiet("button \(s)")
        } }
    }

    func testI11_nothingReachesTheApp() {
        for app in everyAppAction {
            let r = Rig.drawing(tablet: Dictionary(uniqueKeysWithValues: (1..<12).map { ($0, app) }), hold: [3: app, 5: app])
            let set = Settings.inkSet
            for s in 0..<12 where set.tabletButtons[s] != D {
                r.report(); r.press(s); r.stroke(to: 1500, 1500); r.touch(); r.lift()
                r.down(s); r.touch(); r.glide(to: 1700, 1400); r.up(s); r.lift()
                if set.holdButtons[s] != D { r.down(s); r.stay(0.5); r.stroke(to: 1200, 900); r.up(s) }
            }
            for p in [1, 2] { r.pen = p; r.report(); r.touch(); r.report(2000, 2000); r.lift(); r.pen = 0; r.report() }
            r.touch(); r.report(3000, 100); r.leave()
            XCTAssertTrue(r.engine.drawing); r.assertQuiet("\(app)"); r.check()
        }
    }
    func testI11_cursorFollowsThePen() {
        let r = Rig.drawing(); r.report(1800, 1900); assertNear(r.events.last?.point, r.here); r.touch(); r.report(2500, 2100); assertNear(r.events.last?.point, r.here)
        XCTAssertEqual(r.guide, Guide())
    }

    func testI12_inkSetAndBack() {
        let r = Rig(tablet: [0: D, 1: K(1), 2: K(2)], hold: [2: K(3)]); r.report(); r.press(1); r.press(0); r.clear()
        r.press(slot(.ink(.marker))); XCTAssertEqual(r.ink.tool, .marker); r.press(slot(.ink(.blue))); XCTAssertEqual(r.ink.color, .blue)
        XCTAssertEqual(r.actions.map(\.1), [.ink(.marker), .ink(.blue)])
        r.press(slot(D)); r.assertQuiet(); r.press(1); r.down(2); r.quiet(0.5); r.up(2)
        XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false), .key(3, 0, true), .key(3, 0, false)])
    }
    func testI12_groupChangeKeepsDrawing() {
        for touching in [false, true] {
            let r = Rig.drawing(tablet: [1: K(1)]); r.press(slot(.ink(.blue))); r.touch(); r.glide(to: 1500, 1500); if !touching { r.lift() }
            let n = r.sheets.last!.0.strokes.count
            r.set { $0.tabletButtons = Array(repeating: K(9), count: 12); $0.holdButtons = Array(repeating: K(10), count: 12); $0.penButtons = [K(11), K(12)] }
            XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.drawings, [true]); r.report(); XCTAssertEqual(r.strokes.count, n); XCTAssertEqual(r.ink.color, .blue)
            r.report(1600, 1600); r.lift(); r.stroke(to: 2000, 2000); r.press(slot(.ink(.undo))); r.assertQuiet()
            r.engine.stopDrawing(); r.press(1); XCTAssertEqual(r.events.filter(\.isKey), [.key(9, 0, true), .key(9, 0, false)])
        }
    }
    func testI12_groupChangeWhileAButtonIsHeld() {
        for s in 0..<12 where Settings.inkSet.tabletButtons[s] != D && Settings.inkSet.holdButtons[s] != D { for wait in [0.1, 0.5] {
            let r = Rig.drawing(); r.down(s); r.stay(wait); r.set { $0.tabletButtons = Array(repeating: K(9), count: 12); $0.holdButtons = Array(repeating: K(10), count: 12) }
            r.stay(0.5); r.up(s); r.quiet(0.5); r.assertQuiet("button \(s)"); XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.guide, Guide())
        } }
    }

    func testI13_onWithTheTipDown() {
        for hold in [false, true] {
            let r = Rig(tablet: [0: hold ? K(1) : D], hold: hold ? [0: D] : [:])
            r.report(1000, 1000); r.touch(); r.glide(to: 1500, 1500); let end = r.here; r.down(0); if hold { r.stay(0.4) }
            r.check(); assertNear(r.draws.last?.point, end); XCTAssertTrue(r.engine.drawing)
            r.clear(); r.glide(to: 2000, 2000); r.up(0); r.glide(to: 2300, 2000); r.assertQuiet(); XCTAssertEqual(r.strokes, [])
            r.lift(); r.touch(); let a = r.here; r.glide(to: 2600, 2600); r.lift(); r.assertQuiet()
            XCTAssertEqual(r.strokes.count, 1); assertNear(r.strokes.first?.points.first?.at, a); assertNear(r.strokes.first?.points.last?.at, r.here)
        }
    }
    func testI13_offWithTheTipDown() {
        for way in 0..<3 {
            let r = Rig.drawing(); r.touch(); r.glide(to: 1500, 1500); let end = r.here
            if way == 0 { r.down(slot(D)); r.up(slot(D)) } else if way == 1 { r.engine.stopDrawing() } else { r.down(slot(D, hold: true)); r.stay(0.4); r.up(slot(D, hold: true)) }
            XCTAssertFalse(r.engine.drawing); XCTAssertEqual(r.strokes.count, 1); XCTAssertNotNil(r.strokes.first?.endedAt, "way \(way): the stroke on the sheet is ended"); assertNear(r.strokes.first?.points.last?.at, end)
            r.glide(to: 2000, 2200); r.lift(); r.assertQuiet("way \(way)"); r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check(finished: false)
        }
    }
    func testI13_quickOnOffOnWithTheTipDown() {
        let r = Rig(tablet: [slot(D): D]); let d = slot(D); r.report(); r.touch(); r.report(2100)
        for _ in 0..<5 { r.press(d); r.report(r.x + 50) }
        XCTAssertEqual(r.drawings, [true, false, true, false, true]); XCTAssertEqual(r.strokes, []); r.check()
        XCTAssertEqual(r.draws.count { if case .button(_, true, _, _, _) = $0 { true } else { false } }, 1)
    }
    func testI13_keysAndMouseButtonsAreReleased() {
        let r = Rig(tablet: [0: D, 1: K(1), 2: .middleClick, 3: K(2)], hold: [3: K(4)], penButtons: [.rightClick, .none])
        r.report(); r.pen = 1; r.report(); r.down(1); r.down(2); r.down(3); r.stay(0.4); XCTAssertEqual(r.events.filter(\.isKey).count, 2)
        r.down(0); r.check(); r.clear(); r.stay(0.5); r.up(0); r.up(1); r.up(2); r.up(3); r.pen = 0; r.report(); r.assertQuiet(); XCTAssertEqual(r.drawings, [true])
    }
    func testI13_waitingHoldActionOfTheApp() {
        let r = Rig(tablet: [0: D, 1: K(1), 3: K(2)], hold: [1: K(3), 3: .fineArea]); r.report(); r.down(1); r.down(3); r.stay(0.1); r.press(0); r.stay(0.5); r.up(1); r.up(3); r.report(); r.assertQuiet(); XCTAssertEqual(r.drawings, [true]); XCTAssertEqual(r.guide, Guide())
    }
    func testI13_waitingHoldActionOfTheInkSet() {
        for s in 0..<12 where Settings.inkSet.tabletButtons[s] != D {
            let r = Rig.drawing(tablet: [s == 0 ? 11 : s: K(1)], hold: [s: K(2)]); r.down(s); r.stay(0.1); r.engine.stopDrawing(); r.stay(0.5); r.up(s); r.quiet(0.5)
            r.assertQuiet("button \(s)"); XCTAssertEqual(r.drawings, [true, false]); XCTAssertEqual(r.guide, Guide())
        }
    }
    func testI13_onWhileAModeOfTheAppIsActive() {
        for a in [Action.holdToScroll, .straightLine, .fineArea, .rightClick] { for touching in [false, true] {
            let r = Rig(tablet: [0: D, 3: a]); r.report(1000, 1000); r.down(3); if touching { r.touch() }; r.glide(to: 1500, 2000)
            r.down(0); r.up(0); r.check(); r.clear()
            r.glide(to: 1800, 2300); r.assertQuiet("\(a)"); XCTAssertEqual(r.strokes, []); r.up(3); r.report(); XCTAssertEqual(r.guide, Guide(), "\(a)")
            r.lift(); r.stay(0.1); r.stroke(to: 2500, 2600); r.assertQuiet("\(a)"); XCTAssertEqual(r.strokes.count, 1); assertNear(r.strokes.first?.points.last?.at, r.here, 0.01, "\(a)")
        } }
    }
    func testI13_appLineEndsWhereItIs() {
        let r = Rig(tablet: [0: D, 3: .straightLine]); r.report(1000, 1000); r.down(3); r.touch(); let a = r.here; r.glide(to: 1500, 2000); let b = r.here; r.down(0)
        assertNear(r.draws.first?.point, a); assertNear(r.draws.last?.point, b); r.check(); XCTAssertEqual(r.guide, Guide())
    }
    func testI13_offWhileAModeOfTheSheetIsActive() {
        for a in [Action.straightLine, .fineArea] { for touching in [false, true] {
            let s = slot(a, hold: true), r = Rig.drawing(); r.down(s); r.stay(0.4); if touching { r.touch() }; r.glide(to: 1500, 2000)
            r.press(slot(D)); XCTAssertFalse(r.engine.drawing); r.clear(); r.glide(to: 1700, 2300); r.up(s); r.report(); XCTAssertEqual(r.guide, Guide(), "\(a)"); r.assertQuiet("\(a)")
            if touching { XCTAssertEqual(r.strokes.count, 1, "\(a): the stroke ends on the sheet"); XCTAssertNotNil(r.strokes.first?.endedAt) }
            r.lift(); r.touch(); assertNear(r.draws.first?.point, r.here, 0.01, "\(a)"); r.lift(); r.check(finished: false)
        } }
    }

    func testI14_smoothingAndEnds() {
        for (sm, steady) in [(0.0, 0.0), (0.15, 2), (1, 5)] {
            let r = Rig.drawing { $0.smoothing = sm; $0.tapSteadiness = steady }; r.touch(); let a = r.here
            for i in 1...15 { r.report(1000 + i * 150, 1000 + i * 90); assertNear(r.strokes.last?.points.last?.at, r.here, 15 * sm + steady + 0.01, "lag \(sm)") }
            r.lift(); assertNear(r.strokes.last?.points.first?.at, a); assertNear(r.strokes.last?.points.last?.at, r.here, 0.01, "end, smoothing \(sm)")
        }
    }
    private func checkLine(_ k: InkStroke?, _ a: CGPoint, _ b: CGPoint, line: UInt = #line) {
        guard let k, k.points.count >= 2 else { return XCTFail("no line", line: line) }
        assertNear(k.points.first?.at, a, line: line); assertNear(k.points.last?.at, b, line: line); XCTAssertNotNil(k.endedAt, line: line)
        XCTAssertEqual(Set(k.points.map(\.pressure)).count, 1, "one pressure", line: line)
        for p in k.points { XCTAssertLessThan(abs((p.at.x - a.x) * (b.y - a.y) - (p.at.y - a.y) * (b.x - a.x)) / hypot(b.x - a.x, b.y - a.y), 0.01, line: line) }
    }
    func testI14_straightLine() {
        let s = slot(.straightLine, hold: true)
        for wait in [0.05, 0.5] {
            let r = Rig.drawing(); r.down(s); r.stay(wait); r.touch(); let a = r.here; r.glide(to: 1800, 1300); r.glide(to: 2000, 2400)
            XCTAssertEqual(r.strokes, [], "nothing before the pen lifts"); assertNear(r.guide.from, a); assertNear(r.guide.to, r.here)
            r.lift(); XCTAssertEqual(r.strokes.count, 1); checkLine(r.strokes.last, a, r.here); XCTAssertEqual(r.guide, Guide())
            r.touch(); r.glide(to: 3500, 2420); r.up(s); r.lift(); XCTAssertEqual(r.strokes.count, 2); XCTAssertEqual(r.strokes.last?.points.first?.at.y, r.strokes.last?.points.last?.at.y, "exactly level"); r.assertQuiet()
            r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes.count, 1, "a line is one step")
        }
    }
    func testI14_fineWriting() {
        let f = slot(.fineArea, hold: true), l = slot(.straightLine, hold: true)
        for line in [false, true] {
            let r = Rig.drawing(); let a = r.here; r.down(f); r.stay(0.4); if line { r.down(l); r.stay(0.4) }
            XCTAssertEqual(r.guide.area?.width ?? 0, 560, accuracy: 0.01); r.touch(); r.glide(to: 2000, 2500)
            let b = CGPoint(x: a.x + 0.35 * (r.here.x - a.x), y: a.y + 0.35 * (r.here.y - a.y))
            r.up(f); r.glide(to: 2500, 2600); XCTAssertEqual(r.strokes.count, 1); assertNear(r.strokes.last?.points.first?.at, a); assertNear(r.strokes.last?.points.last?.at, b)
            XCTAssertNotNil(r.strokes.last?.endedAt); if line { checkLine(r.strokes.last, a, b); r.up(l) }
            r.lift(); r.touch(); r.report(); assertNear(r.strokes.last?.points.last?.at, r.here); r.lift(); r.assertQuiet(); XCTAssertEqual(r.guide, Guide())
        }
    }
    func testI14_eraserAlongAStraightLine() {
        let r = Rig.drawing(); r.stroke(to: 1000, 3000); r.stay(0.1); r.report(2000, 2000); r.press(slot(.ink(.eraser))); r.down(slot(.straightLine, hold: true)); r.stay(0.4)
        r.touch(); r.report(1500, 3900); r.report(100, 1900); r.lift(); XCTAssertEqual(r.strokes, [])
        r.up(slot(.straightLine, hold: true)); r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes.count, 1)
    }

    func testI15_eachStartIsEmpty() {
        for way in 0..<3 {
            let r = Rig.drawing(); r.press(slot(.ink(.blue))); r.press(slot(.ink(.marker))); r.press(slot(.ink(.thicker))); r.stroke(to: 2000, 2000); r.stroke(to: 1000, 2000); r.press(slot(.ink(.undo)))
            if way == 0 { r.press(slot(D)) } else if way == 1 { r.engine.stopDrawing() } else { r.engine.reset() }
            XCTAssertFalse(r.engine.drawing); XCTAssertEqual(r.drawings, [true, false]); r.quiet(0.2); r.report(500, 500); r.press(0)
            XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.strokes, [], "way \(way)")
            for c in [InkCommand.redo, .undo] { r.press(slot(.ink(c))); XCTAssertEqual(r.strokes, [], "old steps are gone, way \(way)") }
        }
    }
    func testI15_resetInAStroke() {
        for a in [nil, Action.straightLine, .fineArea] { for gap in [0, 0.05, 1] {
            let r = Rig.drawing(); if let a { r.down(slot(a, hold: true)); r.stay(0.4) }; r.touch(); r.glide(to: 1900, 1500); r.engine.reset()
            XCTAssertFalse(r.engine.drawing); XCTAssertFalse(r.engine.inRange); XCTAssertEqual(r.guide, Guide()); XCTAssertNil(r.strokes.first { $0.endedAt == nil })
            let n = r.events.count; r.quiet(gap); XCTAssertEqual(r.events.count, n); r.slots = []; r.clear()
            r.glide(to: 800, 800)
            if gap > 0.1 { assertNear(r.draws.first?.point, r.engine.mapping.point(x: 1845, y: 1465), 0.01, "the pen was gone: a new touch") }
            else { XCTAssertEqual(r.draws, [], "the tip is still down, gap \(gap)") }
            r.lift(); r.clear(); r.stay(0.7); r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check(finished: true)
        } }
    }

    func testI10_earlyTouchStartsDrawingOnTheSheet() {
        for wait in [0.01, 0.1, 0.27] { for upEarly in [false, true] { for s in 0..<12 {
            let r = Rig(tablet: [s: K(1)], hold: [s: D]); r.report(1000, 1000); r.down(s); r.stay(wait); XCTAssertEqual(r.drawings, [])
            r.touch(); let a = r.here; XCTAssertEqual(r.drawings, [true]); XCTAssertEqual(r.strokes.count, 1)
            if upEarly { r.up(s) }; r.glide(to: 1500, 1700, steps: 80); r.lift(); if !upEarly { r.up(s) }; r.quiet(0.5)
            XCTAssertEqual(r.drawings, [true], "button \(s)"); XCTAssertEqual(r.actions.map(\.1), [D]); r.assertQuiet("button \(s)")
            XCTAssertEqual(r.strokes.count, 1); assertNear(r.strokes.first?.points.first?.at, a); assertNear(r.strokes.first?.points.last?.at, r.here)
        } } }
    }
    func testI10_earlyTouchMustBeNew() {
        let r = Rig(tablet: [0: K(1)], hold: [0: D]); r.report(1000, 1000); r.touch(); r.report(1100); r.down(0); r.glide(to: 1300, 1300, steps: 10); XCTAssertEqual(r.drawings, [])
        r.lift(); XCTAssertEqual(r.drawings, []); r.check(); r.clear(); r.touch(); XCTAssertEqual(r.drawings, [true]); XCTAssertEqual(r.strokes.count, 1); r.lift(); r.up(0); r.assertQuiet()
    }
    func testI10_earlyTouchOfAPenThatWasAway() {
        let r = Rig(tablet: [0: K(1)], hold: [0: D]); r.down(0); r.quiet(0.1); r.report(1000, 1000, raw: tip); XCTAssertEqual(r.drawings, [true]); XCTAssertEqual(r.strokes.count, 1); r.lift(); r.up(0); r.assertQuiet()
    }
    func testI10_earlyTouchNeverEndsDrawing() {
        let s = slot(D, hold: true)
        for long in [false, true] {
            let r = Rig.drawing(tablet: [s: K(1)], hold: [s: K(2)]); r.down(s); r.stay(0.1); r.touch(); r.glide(to: 1500, 1500, steps: 10)
            XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.strokes.count, 1)
            if long { r.stay(0.3) }; r.up(s); r.report(1600, 1600); r.lift(); r.quiet(0.5)
            XCTAssertEqual(r.drawings, long ? [true, false] : [true]); XCTAssertEqual(r.actions.map(\.1), [long ? D : Settings.inkSet.tabletButtons[s]]); r.assertQuiet()
        }
    }

    private func pressCounts(_ r: Rig) -> [Int] { r.events.compactMap { if case let .button(.left, true, _, _, c) = $0 { c } else { nil } } }
    func testI15_noSharedDoubleClick() {
        for way in 0..<2 { for taps in 1...2 {
            let r = Rig.drawing(); for _ in 0..<taps { r.touch(); r.stay(0.02); r.lift() }
            if way == 0 { r.engine.stopDrawing() } else { r.press(slot(D)) }
            r.touch(); r.stay(0.02); r.lift(); XCTAssertEqual(pressCounts(r), [1], "way \(way)"); r.stay(0.05); r.touch(); r.lift(); XCTAssertEqual(pressCounts(r), [1, 2], "two taps in the app are still a double click")
        } }
    }
    func testI15_appTapThenSheetTapThenAppTap() {
        let r = Rig(tablet: [0: D]); r.report(1000, 1000); r.touch(); r.lift(); r.press(0); r.touch(); r.lift(); r.engine.stopDrawing(); r.report(); r.touch(); r.lift()
        XCTAssertEqual(pressCounts(r), [1, 1]); XCTAssertEqual(r.strokes.count, 1)
    }

    func testI15_tipDownAtTheEndIsBlockedUntilTheLift() {
        for way in 0..<3 {
            let r = Rig.drawing(); r.touch(); r.glide(to: 1500, 1500)
            if way == 0 { r.engine.stopDrawing() } else if way == 1 { r.engine.reset() } else { r.engine.stopDrawing(); r.engine.reset() }
            XCTAssertNotNil(r.strokes.first?.endedAt); r.stay(0.05); r.glide(to: 2500, 2500, steps: 100); r.report(raw: 1465); r.report(raw: 1300); r.report(raw: 1470); r.report(raw: 900)
            XCTAssertEqual(r.draws, [], "way \(way)"); r.report(raw: 1471); XCTAssertEqual(r.draws, []); r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check()
        }
    }
    func testI15_drawingStartsAgainWithTheTipStillDown() {
        for reset in [false, true] { for reportFirst in [false, true] {
            let r = Rig.drawing(); r.touch(); r.glide(to: 1500, 1500); if reset { r.engine.reset() } else { r.engine.stopDrawing() }
            if reportFirst { r.glide(to: 1600, 1600) }; r.press(0); XCTAssertTrue(r.engine.drawing); r.glide(to: 1900, 1900)
            XCTAssertEqual(r.strokes, [], "reset \(reset), report first \(reportFirst)"); r.lift(); r.stroke(to: 2200, 2300); XCTAssertEqual(r.strokes.count, 1); r.assertQuiet()
        } }
    }
    func testI15_hoverAtTheEndBlocksNothing() {
        for reset in [false, true] {
            let r = Rig.drawing(); r.stroke(to: 1500, 1500); r.stay(0.7); if reset { r.engine.reset() } else { r.engine.stopDrawing() }
            r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check()
        }
    }

    func testI16_penLeavesInAStroke() {
        let r = Rig.drawing { $0.smoothing = 1 }; r.touch(); r.glide(to: 2500, 2500); r.leave()
        XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.strokes.count, 1); XCTAssertNotNil(r.strokes.first?.endedAt); assertNear(r.strokes.first?.points.last?.at, r.here)
        r.report(1200, 1200); r.report(1500, 1200); r.lift(); XCTAssertEqual(r.strokes.count, 2); r.assertQuiet(); XCTAssertEqual(r.drawings, [true])
    }
    func testI16_buttonsDoNotDrawOrMove() {
        for sm in [0, 1.0] {
            let r = Rig.drawing { $0.smoothing = sm }; r.touch(); r.report(1500, 1500); r.report(2000, 2000); let k = r.strokes; r.clear()
            let s = slot(.straightLine, hold: true); r.down(s); XCTAssertEqual(r.strokes, k, "smoothing \(sm)"); XCTAssertEqual(r.events, [])
            r.leave(); r.clear(); r.up(s); r.press(slot(.ink(.blue))); XCTAssertEqual(r.events, []); XCTAssertFalse(r.engine.inRange)
        }
    }
    func testI16_shortAndHold() {
        let s = slot(.straightLine, hold: true), short = Settings.inkSet.tabletButtons[s]
        let r = Rig.drawing(); r.press(slot(.ink(.marker))); r.clear(); r.down(s); r.quiet(0.28); XCTAssertEqual(r.actions.count, 0); r.up(s); XCTAssertEqual(r.actions.map(\.1), [short])
        r.clear(); r.press(slot(.ink(.marker))); r.down(s); r.quiet(0.4); r.up(s); XCTAssertEqual(r.actions.map(\.1), [.ink(.marker), .straightLine]); XCTAssertEqual(r.ink.tool, .marker)
        XCTAssertEqual(r.pressed.last, [])
    }
    func testI16_identifying() {
        let r = Rig.drawing(); r.stroke(to: 2000, 2000); let old = r.strokes; r.engine.identifying = true; r.pressed = []
        for s in 0..<12 { r.press(s); r.down(s); r.quiet(0.4); r.up(s) }
        for p in [1, 2] { r.pen = p; r.report(); r.pen = 0; r.report() }
        XCTAssertTrue(r.engine.drawing); XCTAssertEqual(r.strokes, old); XCTAssertEqual(r.ink.tool, .pen); XCTAssertEqual(r.pressed.filter { !$0.isEmpty }.count, 26); r.assertQuiet()
        r.engine.identifying = false; r.press(slot(D)); XCTAssertFalse(r.engine.drawing)
    }
    func testI16_identifyingBlocksTheStart() { let r = Rig(tablet: [0: D]); r.engine.identifying = true; r.press(0); XCTAssertEqual(r.drawings, []) }
    func testI16_pointsInsideTheScreen() {
        for rot in [0, 90, 180, 270] {
            let r = Rig.drawing { $0.rotation = rot; $0.smoothing = 1; $0.areaScale = 0.5 }; r.touch()
            for (x, y) in [(0, 0), (4096, 4096), (0, 5000), (65535, 0)] { r.report(x, y, raw: 0) }; r.lift(); r.check()
            for p in r.strokes.flatMap(\.points) { XCTAssertTrue(p.at.x >= 100 && p.at.x <= 1700 && p.at.y >= 50 && p.at.y <= 1050, "\(p)"); XCTAssertTrue((0...1).contains(p.pressure)) }
        }
    }
    func testI16_commandInAStroke() {
        for c in InkCommand.allCases {
            guard let s = Settings.inkSet.tabletButtons.firstIndex(of: .ink(c)) else { continue }
            let r = Rig.drawing(); r.stroke(to: 1500, 1000); r.stay(0.7); r.report(1000, 2000); r.touch(); r.glide(to: 1500, 2000); r.press(s)
            XCTAssertEqual(r.strokes.count, c == .undo ? 1 : c == .clear ? 0 : 2, "\(c)"); XCTAssertNil(r.strokes.first { $0.endedAt == nil }, "\(c)")
            let old = r.strokes; r.glide(to: 1500, 3000); r.lift(); XCTAssertEqual(r.strokes, old, "\(c): a move without begin does nothing")
        }
    }
    func testI16_fadingInkGoesAwayByTicks() {
        let r = Rig.drawing(); r.press(slot(.ink(.fading))); r.stroke(to: 2000, 2000); XCTAssertEqual(r.strokes.count, 1); r.quiet(InkSheet.fadeTime * 0.8); XCTAssertEqual(r.strokes.count, 1); r.quiet(InkSheet.fadeTime * 0.4)
        XCTAssertEqual(r.strokes, [], "onInk tells that the stroke is gone"); XCTAssertEqual(r.sheets.last?.1 ?? 0, r.t, accuracy: InkSheet.fadeTime)
    }
    func testI16_actionsSurviveSaving() throws {
        var s = Settings(); s.tabletButtons = Array((InkCommand.allCases.map { .ink($0) } + [D]).prefix(12)); s.holdButtons[0] = D; s.holdButtons[1] = .ink(.clear); s.penButtons = [D, .ink(.eraser)]
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)), s)
    }

    func testI17_inkSet() {
        let s = Settings.inkSet; XCTAssertEqual(s.penButtons.count, 2); XCTAssertEqual(s.tabletButtons.count, 12); XCTAssertEqual(s.holdButtons.count, 12)
        XCTAssertTrue((s.tabletButtons + s.holdButtons + s.penButtons).contains(D))
        for a in s.tabletButtons + s.holdButtons + s.penButtons { if case .key = a { XCTFail("\(a) would send a key") } }
    }
}
let everyAppAction: [Action] = [.none, .rightClick, .middleClick, .scrollUp, .scrollDown, .holdToScroll, .nextScreen, .straightLine, .fineArea, K(40, 0x100000), .ink(.undo), .wheel, .ink(.circle)]
