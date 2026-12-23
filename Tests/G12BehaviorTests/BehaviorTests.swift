import XCTest
import G12Core

// Tests for docs/behavior.md. Each name starts with the requirement number.

let everyAction: [Action] = [.none, .rightClick, .middleClick, .scrollUp, .scrollDown, .holdToScroll, .nextScreen,
                             .straightLine, .fineArea, K(40, 0x100000)]

final class AlwaysTests: XCTestCase {
    func testR1_everyActionWithEveryInterruption() {
        let stops: [(String, (Rig) -> Void)] = [
            ("nothing", { _ in }), ("pen leaves", { $0.leave() }), ("reset", { $0.engine.reset() }),
            ("settings cleared", { r in r.set { $0.tabletButtons = Array(repeating: .none, count: 12); $0.holdButtons = $0.tabletButtons; $0.penButtons = [.none, .none] } }),
            ("settings to other key", { r in r.set { $0.tabletButtons = Array(repeating: K(50), count: 12); $0.holdButtons = Array(repeating: K(51), count: 12); $0.penButtons = [K(52), K(53)] } }),
            ("identifying", { $0.engine.identifying = true }),
            ("identifying on, off", { $0.engine.identifying = true; $0.report(); $0.engine.identifying = false }),
            ("lift", { $0.lift() }), ("touch", { $0.touch() }),
            ("other button", { $0.down(5); $0.report(); $0.up(5) }),
            ("other button stays", { $0.down(5) }),
            ("next screen", { $0.engine.mapping = Mapping(settings: $0.settings, screen: screenB) }),
        ]
        for action in everyAction { for place in 0..<3 { for touching in [false, true] { for wait in [0.02, 0.35] {
            for (n1, s1) in stops { for (n2, s2) in stops {
                let r = Rig(tablet: [0: place == 0 ? action : K(60), 5: .rightClick], hold: place == 1 ? [0: action] : [:],
                            penButtons: [place == 2 ? action : .none, .none])
                r.report(); if touching { r.touch() }
                if place == 2 { r.pen = 1; r.report() } else { r.down(0) }
                r.stay(wait); r.report(r.x + 60, r.y + 40)
                s1(r); r.report(r.x + 30); s2(r); r.report(r.x + 30)
                r.pen = 0; r.slots = []; r.raw = hover; r.report(); r.leave()
                var c = Checker()
                if let e = c.feed(r.events, screens: [screenA, screenB]) ?? c.stuck {
                    return XCTFail("\(e): \(action) place \(place) touching \(touching) wait \(wait), \(n1), \(n2)\n\(r.dump)")
                }
                if r.guide != Guide() { return XCTFail("guide left: \(action) place \(place) touching \(touching) wait \(wait), \(n1), \(n2)") }
            } }
        } } } }
    }
    func testR1_severalKeysReleasedInAnyOrder() {
        for order in [[0, 1, 2], [2, 1, 0], [1, 0, 2]] {
            let r = Rig(tablet: [0: K(1), 1: K(2), 2: K(3)])
            r.down(0); r.down(1); r.down(2)
            for s in order { r.up(s) }
            XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(2, 0, true), .key(3, 0, true)] + order.map { .key(UInt16($0 + 1), 0, false) })
        }
    }
    func testR1_resetReleasesAtOnce() {
        let r = Rig(tablet: [0: K(1), 1: .rightClick, 2: .fineArea], penButtons: [K(4), .none])
        r.pen = 1; r.report(); r.down(0); r.down(1); r.down(2); r.engine.reset()
        r.check()
        r.report(); r.up(0, 1, 2); r.pen = 0; r.report(); r.leave(); r.check()
    }
    func testR1_settingsChangeReleasesTheOldKey() {
        let r = Rig(tablet: [0: K(1)])
        r.down(0); r.set { $0.tabletButtons[0] = K(2) }; r.up(0); r.check()
        XCTAssertEqual(r.events.filter { $0 == .key(1, 0, false) }.count, 1)
    }

    func testR2_enterAndLeaveAlternateAndTipIsReleasedFirst() {
        let r = Rig()
        for _ in 0..<3 { r.report(); r.touch(); r.report(r.x + 50); r.leave() }
        r.check()
        XCTAssertEqual(r.events.filter(\.isProx).count, 6)
    }
    func testR2_tabletRightClickIsUpAtLeave() {
        let r = Rig(tablet: [0: .rightClick], penButtons: [.middleClick, .none])
        r.pen = 1; r.report(); r.down(0); r.report(); r.leave()
        r.check(); r.up(0); r.check()
    }

    func testR3_goneOnlyAfterATenthOfASecond() {
        let r = Rig(); r.autoTick = false
        r.report(); r.touch()
        r.engine.tick(at: r.t + 0.09); XCTAssertTrue(r.engine.inRange)
        r.engine.tick(at: r.t + 0.105); XCTAssertFalse(r.engine.inRange)
        r.check()
    }
    func testR3_buttonReportsAreNotPenData() {
        let r = Rig(tablet: [0: K(1)]); r.autoTick = false; r.settles = false
        r.report(); let last = r.t
        r.t = last + 0.05; r.down(0); r.t = last + 0.09; r.up(0)
        r.engine.tick(at: last + 0.12)
        XCTAssertFalse(r.engine.inRange, "only button reports came for 0.12 s")
    }
    /// Ticks come each 25 ms, so new pen data can come after 0.1 s but before the tick that would see the gap.
    func testR3_quickButtonReportsAreNotPenData() {
        for (down, up) in [(0.01, 0.08), (0.06, 0.07)] {
            let r = Rig(tablet: [0: K(1)]); r.autoTick = false; r.settles = false
            r.report(); let last = r.t
            r.t = last + down; r.down(0); r.t = last + up; r.up(0)
            r.engine.tick(at: last + 0.105)
            XCTAssertFalse(r.engine.inRange, "no pen data for 0.105 s, button down after \(down) s, up after \(up) s")
        }
    }
    func testR8_severalButtonsWhileThePenIsAway() {
        let r = Rig(tablet: [0: K(1), 1: K(2)]); r.settles = false
        r.report(); r.touch(); r.leave(); r.clear()
        for _ in 0..<5 { r.down(0); r.down(1); r.up(0); r.up(1) }
        XCTAssertFalse(r.engine.inRange); XCTAssertTrue(r.events.allSatisfy(\.isKey), r.dump)
    }
    func testR3_gapThatEndsBetweenTwoTicks() {
        let r = Rig(); r.autoTick = false
        r.report(); r.touch(); let last = r.t
        for i in 1...4 { r.engine.tick(at: last + 0.0245 * Double(i)) }
        r.t = last + 0.111; r.report(3000, 3000)
        XCTAssertEqual(r.events.filter(\.isProx).count, 3, "no pen data for 0.117 s: leave, then enter\n\(r.dump)")
        r.lift(); r.check()
    }
    func testR3_resetLeavesNothingWaiting() {
        for hold in everyAction where hold != .none {
            let r = Rig(tablet: [0: K(1)], hold: [0: hold])
            r.report(); r.down(0); r.stay(0.1); r.engine.reset()
            XCTAssertFalse(r.engine.inRange); r.check()
            let n = r.events.count
            r.quiet(1)
            XCTAssertEqual(r.events.count, n, "\(hold) after reset\n\(r.dump)")
            XCTAssertEqual(r.guide, Guide())
        }
    }
    func testR3_resetInALineOrFineWriting() {
        for a in [Action.straightLine, .fineArea, .holdToScroll] {
            let r = Rig(tablet: [0: a])
            r.report(); r.down(0); r.touch(); r.glide(to: 2600, 2500); r.engine.reset()
            XCTAssertEqual(r.guide, Guide(), "\(a)"); XCTAssertFalse(r.engine.inRange); r.check()
            let n = r.events.count
            r.quiet(1); XCTAssertEqual(r.events.count, n, "\(a)\n\(r.dump)")
        }
    }
    func testR3_resetReportsNoButtonsPressed() {
        let r = Rig(tablet: [0: K(1)]); r.down(0); r.engine.reset()
        XCTAssertEqual(r.pressed.last, [])
    }

    func testR3_tipDownAtResetIsBlockedUntilTheLift() {
        for a in [Action.none, .straightLine, .fineArea, .holdToScroll] {
            let r = Rig(tablet: [0: a]); r.report(1000, 1000); r.down(0); r.touch(); r.glide(to: 1500, 1500); r.engine.reset(); r.check(); r.slots = []; r.clear()
            r.stay(0.05); r.glide(to: 2500, 2500, steps: 100); r.report(raw: 1465); r.report(raw: 1200)
            XCTAssertEqual(r.draws, [], "\(a)"); r.lift(); r.touch(); assertNear(r.draws.first?.point, r.here, 0.01, "\(a)"); r.lift()
        }
    }
    func testR3_twoResetsWithTheTipDown() {
        for between in [false, true] {
            let r = Rig(); r.report(); r.touch(); r.report(2100); r.engine.reset(); if between { r.report(2150) }; r.engine.reset(); r.clear(); r.report(2200); r.report(2300)
            XCTAssertEqual(r.draws, [], "the tip did not lift, report between the resets: \(between)")
        }
    }
    func testR3_resetInTheLiftMargin() {
        let r = Rig(); r.report(); r.touch(); r.report(raw: 1460); r.engine.reset(); r.clear(); r.report(2050, raw: 1455); r.report(raw: 1300); XCTAssertEqual(r.draws, [], "the tip did not lift")
    }
    func testR3_resetWithoutTouchBlocksNothing() {
        for away in [false, true] {
            let r = Rig(); r.report(); if away { r.touch(); r.report(2050); r.leave() }; r.engine.reset(); r.clear(); r.report(2100, 2100, raw: tip)
            assertNear(r.draws.first?.point, r.here, 0.01, "away \(away)"); r.lift()
        }
    }
    func testR3_awayAfterResetThenTheFirstReportTouches() {
        for resets in 1...2 { for gap in [0.11, 1] { for ticks in [true, false] {
            let r = Rig(); r.report(); r.touch(); r.report(2050); for _ in 0..<resets { r.engine.reset() }
            r.autoTick = ticks; r.quiet(gap); r.clear(); r.report(2500, 2500, raw: tip); let a = r.here; r.autoTick = true
            r.glide(to: 2900, 2700); r.lift()
            assertNear(r.draws.first?.point, a, 0.01, "gap \(gap), ticks \(ticks)"); assertNear(r.draws.last?.point, r.here); r.leave(); r.check()
        } } }
    }
    func testR3_shortGapAfterResetIsNotALift() {
        let r = Rig(); r.report(); r.touch(); r.report(2050); r.engine.reset(); r.quiet(0.08); r.clear(); r.glide(to: 2500, 2500); XCTAssertEqual(r.draws, [])
    }
    func testR4_allCornersAndSettings() {
        for screen in [screenA, screenB, CGRect(x: 0, y: 0, width: 900, height: 1600)] {
            for rotation in [0, 90, 180, 270] { for scale in [0.5, 0.8, 1] { for keep in [false, true] { for mode in [[], [0], [1], [0, 1]] {
                let r = Rig(screen: screen, tablet: [0: .fineArea, 1: .straightLine]) {
                    $0.rotation = rotation; $0.areaScale = scale; $0.keepProportions = keep; $0.smoothing = 1; $0.tapSteadiness = 5
                }
                r.report(3000, 1000); for s in mode { r.down(s) }
                for (x, y) in [(0, 0), (4096, 4096), (0, 4096), (4096, 0), (5000, 4600), (65535, 65535)] {
                    r.report(x, y); r.report(raw: 0); r.report(4096 - min(x, 4096), y); r.report(raw: 1449); r.report(raw: 1465); r.report(raw: 65535)
                }
                r.slots = []; r.report(); r.leave()
                r.check([screen])
                for g in r.guides { if let a = g.area { XCTAssertTrue(screen.insetBy(dx: -0.001, dy: -0.001).contains(a), "\(a)") } }
            } } } }
        }
    }
    func testR4_mouseButtonBeforeAnyPenData() {
        let r = Rig(tablet: [0: .rightClick])
        r.down(0); r.up(0); r.check()
    }
    /// The cursor is still on the old screen (R8), so both screens are accepted here.
    func testR4_mouseButtonAfterNextScreen() {
        let r = Rig(tablet: [0: .rightClick])
        r.report(); r.leave(); r.clear()
        r.engine.mapping = Mapping(settings: r.settings, screen: screenB)
        r.down(0); r.up(0); r.check([screenA, screenB])
        r.clear(); r.report(r.x + 50); r.down(0); r.up(0); r.leave(); r.check([screenB])
    }
}

final class PenTests: XCTestCase {
    func testR5_tipLimits() {
        let r = Rig()
        r.report(); r.report(raw: 1450); XCTAssertEqual(r.draws, [])
        r.report(raw: 1449); XCTAssertEqual(r.draws.count { if case .button(.left, true, _, _, _) = $0 { true } else { false } }, 1)
        r.report(raw: 1460); r.report(raw: 1470); r.check(finished: false)
        XCTAssertFalse(r.events.contains { if case .button(_, false, _, _, _) = $0 { true } else { false } }, "1470 does not lift")
        r.report(raw: 1471); r.check()
        r.clear(); r.report(raw: 1460); XCTAssertEqual(r.draws, [], "1460 does not touch")
    }
    func testR5_firmnessDoesNotMoveTheLimits() {
        for f in validFirmness {
            let r = Rig { $0.firmness = f }
            r.report(raw: 1450); XCTAssertEqual(r.draws, []); r.report(raw: 1449); XCTAssertFalse(r.draws.isEmpty, "\(f)")
        }
    }

    private func clicks(gap: Double, dx: Int) -> [Int] {
        let r = Rig()
        r.report(); r.touch(); r.stay(0.04); r.lift(); r.stay(gap); r.report(r.x + dx); r.touch(); r.stay(0.04); r.lift(); r.check()
        return r.events.compactMap { if case let .button(.left, _, _, _, c) = $0 { c } else { nil } }
    }
    func testR6_doubleClick() {
        XCTAssertEqual(clicks(gap: 0.12, dx: 0), [1, 1, 2, 2])
        XCTAssertEqual(clicks(gap: 0.12, dx: 3), [1, 1, 2, 2])
        XCTAssertEqual(clicks(gap: 2, dx: 0), [1, 1, 1, 1])
        XCTAssertEqual(clicks(gap: 0.12, dx: 800), [1, 1, 1, 1])
    }
    func testR6_doubleClickWhenThePenLeavesBetweenTaps() {
        let r = Rig()
        r.report(); r.touch(); r.stay(0.04); r.lift(); r.quiet(0.15); r.report(); r.touch(); r.lift(); r.check()
        XCTAssertEqual(r.events.compactMap { if case let .button(.left, true, _, _, c) = $0 { c } else { nil } }, [1, 2])
    }

    func testR7_startEndAndLag() {
        for s in [0, 0.15, 0.5, 1] { for steady in [0.0, 2, 5] { for step in [3, 40, 300] {
            let r = Rig { $0.smoothing = s; $0.tapSteadiness = steady }
            r.report(500, 500); r.report(1000, 1000); r.touch()
            let start = r.here
            for i in 0..<12 {
                r.report(r.x + step, r.y + (i % 4 < 2 ? step : -step / 2))
                assertNear(r.draws.last?.point, r.here, 15 * s + steady + 0.01, "lag, smoothing \(s) steady \(steady)")
            }
            r.lift()
            assertNear(r.draws.first?.point, start, 0.01, "start"); assertNear(r.draws.last?.point, r.here, 0.01, "end")
            r.check()
        } } }
    }
    func testR7_endWhenThePenLeavesWithoutLift() {
        let r = Rig { $0.smoothing = 1 }
        r.report(1000, 1000); r.touch(); r.glide(to: 3000, 2000); r.leave(); r.check()
        assertNear(r.draws.last?.point, r.here, 0.01, "last pen point")
    }
    func testR7_recordings() throws {
        for name in ["edges", "pen-button-1", "pen-button-2", "pressure", "taps"] { for (s, steady) in [(0.0, 0.0), (0.15, 2.0), (1.0, 5.0)] {
            let r = Rig { $0.smoothing = s; $0.tapSteadiness = steady }
            var strokes = 0, start: CGPoint?, last = CGPoint.zero, tick = 0.0, at = 0.0
            for (t, b) in try recording(name) {
                while tick < t { r.engine.tick(at: 100 + tick); tick += 0.025 }
                let rep = try XCTUnwrap(Report(b)), p = r.engine.mapping.point(x: rep.x, y: rep.y)
                let n = r.events.count
                r.engine.handle(rep, at: 100 + t)
                for e in r.events[n...] {
                    if case let .button(.left, down, q, _, _) = e {
                        if down { start = p; strokes += 1; assertNear(q, p, 0.01, "\(name) start") }
                        else if hypot(q.x - p.x, q.y - p.y) > steady + 0.01 { assertNear(q, last, steady + 0.01, "\(name) end at \(t)") }
                    } else if case let .move(q, .left?, _, _) = e, start != nil {
                        assertNear(q, p, 15 * s + steady + 0.01, "\(name) lag at \(t), smoothing \(s)")
                    }
                }
                last = p; at = t
            }
            r.engine.tick(at: 100 + at + 0.2)
            r.check(); XCTAssertFalse(r.engine.inRange)
            if name == "taps" || name == "pressure" { XCTAssertGreaterThan(strokes, 0, name) }
        } }
    }
}

final class TabletButtonTests: XCTestCase {
    func testR8_keepCursorAndRange() {
        let r = Rig(tablet: [1: K(1)]) { $0.smoothing = 1 }
        r.pen = 1; r.report(); r.touch(); r.report(3000, 3000); r.leave(); r.pen = 1; r.clear()
        for s in [0, 1] { r.down(s); r.up(s); r.quiet(0.05) }     // the reports still say "touching, pen button 1"
        XCTAssertFalse(r.engine.inRange)
        XCTAssertEqual(r.events, [.key(1, 0, true), .key(1, 0, false)])
    }
    func testR8_noCursorChangeInAStroke() {
        for smoothing in [0, 1.0] {
            let r = Rig { $0.smoothing = smoothing }
            r.report(1000, 1000); r.touch(); r.report(1600, 1600); r.report(2200, 2200)
            let at = r.draws.last?.point
            r.clear(); r.down(0); r.up(0)
            for p in r.events.compactMap(\.point) { assertNear(p, at, 0.01, "button moved the cursor, smoothing \(smoothing)") }
        }
    }
    func testR8_buttonComesUpAfterReset() {
        for raw in [hover, tip] {
            let r = Rig(tablet: [0: K(1)]); r.settles = false
            r.report(); r.report(raw: raw); r.down(0); r.leave(); r.engine.reset(); r.clear()
            r.up(0)
            XCTAssertFalse(r.engine.inRange, "a button report brought the pen into range")
            XCTAssertEqual(r.events, [])
        }
    }
    func testR8_sameDataAfterThePenIsGone() {
        let changes: [(Rig) -> Void] = [{ $0.x += 1 }, { $0.y += 1 }, { $0.raw += 1 }, { $0.pen = 1 }]
        for change in changes {
            let r = Rig(tablet: [0: K(1)]); r.report(); r.touch(); r.leave(); r.clear(); r.stay(0.3); r.down(0); r.stay(0.3); r.up(0); r.stay(0.3)
            XCTAssertFalse(r.engine.inRange); XCTAssertEqual(r.events, [.key(1, 0, true), .key(1, 0, false)])
            r.clear(); change(r); r.report(); XCTAssertTrue(r.engine.inRange); XCTAssertEqual(r.events.filter(\.isProx).count, 1)
            assertNear(r.draws.first?.point, r.here); r.stay(0.3); XCTAssertTrue(r.engine.inRange, "the same data again is pen data while the pen is near"); r.pen = 0; r.lift()
        }
    }
    func testR8_recordedKeysInOrder() throws {
        let r = Rig(tablet: Dictionary(uniqueKeysWithValues: (0..<12).map { ($0, K(UInt16($0 + 1))) }))
        for (t, b) in try recording("keys") { r.engine.tick(at: t); r.engine.handle(Report(b)!, at: t) }
        XCTAssertFalse(r.engine.inRange)
        XCTAssertEqual(r.events, (1...12).flatMap { [Ev.key($0, 0, true), .key($0, 0, false)] })
        XCTAssertEqual(r.pressed, (0..<12).flatMap { [Set([$0]), []] })
    }

    func testR9_keyFollowsTheButton() {
        let r = Rig(tablet: [0: K(7, 0x20000)])
        r.down(0); XCTAssertEqual(r.events, [.key(7, 0x20000, true)])
        r.quiet(1); XCTAssertEqual(r.events.count, 1)
        r.up(0); XCTAssertEqual(r.events, [.key(7, 0x20000, true), .key(7, 0x20000, false)])
    }
    func testR9_keyStaysDownWhenThePenLeaves() {
        let r = Rig(tablet: [0: K(7)])
        r.report(); r.down(0); r.leave()
        XCTAssertEqual(r.events.filter(\.isKey), [.key(7, 0, true)], "ends when the button comes up")
        r.up(0); r.check()
    }
    func testR9_mouseScrollAndNextScreen() {
        for (a, b) in [(Action.rightClick, MouseButton.right), (.middleClick, .middle)] {
            let r = Rig(tablet: [0: a]); r.report(); r.down(0); r.report()
            XCTAssertEqual(r.draws.first?.point, r.here)
            guard case .button(b, true, _, _, _)? = r.draws.first else { return XCTFail(r.dump) }
            r.up(0); r.report(); r.check()
        }
        let r = Rig(tablet: [0: .scrollUp, 1: .scrollDown, 2: .nextScreen])
        r.down(0); r.up(0); r.down(1); r.up(1)
        let l = r.events.compactMap { if case let .scroll(n) = $0 { n } else { nil } }
        XCTAssertEqual(l.count, 2); XCTAssertLessThan(l[0] * l[1], 0)
        r.clear(); r.down(2); r.quiet(1); r.up(2); XCTAssertEqual(r.events, [.next])
    }

    private func press(_ time: Double, penNear: Bool) {
        let r = Rig(tablet: [0: K(1)], hold: [0: K(2)])
        if penNear { r.report() }
        r.down(0); if penNear { r.stay(time - 0.001) } else { r.quiet(time - 0.001) }
        r.up(0); r.quiet(1)
        let k: UInt16 = time < 0.3 ? 1 : 2
        XCTAssertEqual(r.events.filter(\.isKey), [.key(k, 0, true), .key(k, 0, false)], "button down \(time) s")
    }
    func testR10_justUnder() { press(0.29, penNear: false); press(0.29, penNear: true) }
    func testR10_justOverWithThePenNear() { press(0.32, penNear: true) }
    func testR10_justOverBetweenTwoTicks() { press(0.32, penNear: false) }
    func testR10_holdLastsUntilTheButtonComesUp() {
        let r = Rig(tablet: [0: K(1)], hold: [0: K(2)])
        r.down(0); r.quiet(0.28); XCTAssertEqual(r.events, []); r.quiet(0.06)
        XCTAssertEqual(r.events, [.key(2, 0, true)]); r.quiet(1); XCTAssertEqual(r.events.count, 1); r.up(0); r.check()
        XCTAssertEqual(r.events.count, 2)
    }
    func testR10_buttonsHaveTheirOwnTime() {
        let r = Rig(tablet: [0: K(1), 1: K(3)], hold: [0: K(2), 1: K(4)])
        r.down(0); r.quiet(0.2); r.down(1); r.quiet(0.2); r.up(1); r.up(0)
        XCTAssertEqual(r.events, [.key(2, 0, true), .key(3, 0, true), .key(3, 0, false), .key(2, 0, false)])
    }
    func testR10_penLeavesWhileWaiting() {
        let r = Rig(tablet: [0: K(1)], hold: [0: K(2)])
        r.report(); r.down(0); r.quiet(0.5); r.up(0)
        XCTAssertEqual(r.events.filter(\.isKey), [.key(2, 0, true), .key(2, 0, false)])
        r.clear(); r.report(); r.stay(0.1); r.quiet(0.05); r.down(0); r.quiet(0.2); r.up(0)
        XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false)])
    }
    func testR10_neverBothWhenSettingsChangeWhileWaiting() {
        for wait in [0.1, 0.5] {
            let r = Rig(tablet: [0: K(1)], hold: [0: K(2)])
            r.down(0); r.quiet(0.1); r.set { $0.tabletButtons[0] = K(3); $0.holdButtons[0] = K(4) }; r.quiet(wait); r.up(0); r.quiet(1); r.check()
            XCTAssertLessThanOrEqual(r.events.count, 2, r.dump)
        }
    }
    func testR10_touchDoesNotLoseTheShortPress() {
        let r = Rig(tablet: [0: K(1)], hold: [0: K(2)])
        r.report(); r.touch(); r.down(0); r.stay(0.1); r.up(0); r.lift()
        XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false)])
    }

    func testR11_onceForEachChange() {
        let r = Rig(tablet: [0: K(1), 1: K(2)], hold: [1: K(3)], penButtons: [K(8), .none])
        r.report(); r.down(0); r.down(1); r.stay(0.4); r.up(0); r.stay(0.05); r.up(1)
        XCTAssertEqual(r.pressed, [[0], [0, 1], [1], []])
        XCTAssertEqual(r.actions.map(\.0).sorted(), [0, 1])
        XCTAssertEqual(r.actions.first { $0.0 == 1 }?.1, K(3)); XCTAssertEqual(r.actions.first { $0.0 == 0 }?.1, K(1))
        r.clear(); r.pen = 1; r.report(); r.stay(0.05); r.pen = 0; r.report()
        XCTAssertEqual(r.pressed, [[101], []]); XCTAssertEqual(r.actions.count, 0)
        r.pen = 2; r.report(); XCTAssertEqual(r.pressed.last, [102])
        r.clear(); r.down(1); r.up(1); XCTAssertEqual(r.actions.map(\.1), [K(2)])
        XCTAssertEqual(r.pressed, [[1, 102], [102]])
    }
    func testR11_penButtonIsUpAfterThePenLeaves() {
        let r = Rig(tablet: [0: K(1)], penButtons: [K(8), .none])
        r.pen = 1; r.report(); r.down(0); r.leave()
        XCTAssertEqual(r.pressed.last, [0]); r.up(0); XCTAssertEqual(r.pressed.last, [])
    }

    func testR12_identifyingDoesNothing() {
        for a in everyAction {
            let r = Rig(tablet: [0: a, 1: K(1)], hold: [1: a], penButtons: [a, .none])
            r.engine.identifying = true
            r.report()
            let base = r.events
            r.down(0); r.up(0); r.down(1); r.quiet(0.05); r.stay(0.4); r.up(1); r.pen = 1; r.report(); r.pen = 0; r.report()
            XCTAssertEqual(r.pressed, [[0], [], [1], [], [101], []])
            XCTAssertTrue(r.events[base.count...].allSatisfy { if case .move(_, nil, _, _) = $0 { true } else { $0.isProx } }, "\(a)\n\(r.dump)")
            XCTAssertEqual(r.guides.filter { $0 != Guide() }, [])
        }
    }
    func testR12_turnedOnWhileWaitingOrHeld() {
        let r = Rig(tablet: [0: K(1), 1: K(3)], hold: [0: K(2)])
        r.down(1); r.down(0); r.engine.identifying = true; r.quiet(0.5); r.up(0); r.up(1); r.check()
        XCTAssertFalse(r.events.contains(.key(1, 0, true)) || r.events.contains(.key(2, 0, true)), r.dump)
    }
}
