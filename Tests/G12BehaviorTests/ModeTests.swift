import XCTest
import G12Core

final class ScrollTests: XCTestCase {
    func testR13_pansAndKeepsTheCursor() {
        for (tab, hold, pen) in [([0: Action.holdToScroll], [:], false), ([0: K(1)], [0: Action.holdToScroll], false), ([:], [:], true)] as [([Int: Action], [Int: Action], Bool)] {
            for touching in [false, true] {
                let r = Rig(tablet: tab, hold: hold, penButtons: [pen ? .holdToScroll : .none, .none])
                r.report()
                if pen { r.pen = 1; r.report() } else { r.down(0) }
                r.stay(0.4); let cursor = r.here; r.clear()
                if touching { r.touch() }
                r.glide(to: 2500, 2600)
                XCTAssertFalse(r.events.filter(\.isPan).isEmpty)
                XCTAssertEqual(r.draws, [])
                for p in r.events.compactMap(\.point) { assertNear(p, cursor, 0.01, "cursor moved") }
                if pen { r.pen = 0; r.report() } else { r.up(0) }
                r.clear(); r.glide(to: 2700, 2600)
                XCTAssertEqual(r.draws, []); XCTAssertTrue(r.events.filter(\.isPan).isEmpty)
                r.lift(); XCTAssertEqual(r.draws, [])
                r.touch(); XCTAssertEqual(r.draws.first?.point, r.here); r.lift(); r.check(finished: false)
            }
        }
    }
    func testR13_startsInAStroke() {
        let r = Rig(tablet: [0: .holdToScroll])
        r.report(); r.touch(); r.glide(to: 2300, 2300); r.down(0); r.report(); r.check()
        r.clear(); r.glide(to: 2500, 2600); XCTAssertEqual(r.draws, []); r.up(0); r.glide(to: 2600, 2600); XCTAssertEqual(r.draws, [])
        r.lift(); r.touch(); XCTAssertFalse(r.draws.isEmpty)
    }
    func testR13_tapWhileHeld() {
        let r = Rig(tablet: [0: .holdToScroll])
        r.report(); r.down(0); for _ in 0..<3 { r.touch(); r.stay(0.05); r.lift(); r.stay(0.05) }; r.up(0); r.report()
        XCTAssertEqual(r.draws, [])
    }
    func testR13_twoScrollButtons() {
        let r = Rig(tablet: [0: .holdToScroll, 1: .holdToScroll])
        r.report(); r.down(0); r.down(1); r.touch(); r.up(1); r.clear(); r.glide(to: 2500, 2500)
        XCTAssertEqual(r.draws, []); XCTAssertFalse(r.events.filter(\.isPan).isEmpty, "button 0 is still held")
        r.up(0)
    }
    func testR13_withStraightLineAndFineWriting() {
        for other in [Action.straightLine, .fineArea] { for first in [0, 1] {
            let r = Rig(tablet: [0: .holdToScroll, 1: other])
            r.report(); r.down(first); r.down(1 - first); r.touch(); r.glide(to: 2500, 2500); r.up(0)
            r.glide(to: 2600, 2500); r.lift()
            XCTAssertEqual(r.draws, [], "\(other)\n\(r.dump)")
            r.up(1); r.report(); XCTAssertEqual(r.guide, Guide())
        } }
    }
    func testR13_startsInALine() {
        let r = Rig(tablet: [0: .holdToScroll, 1: .straightLine])
        r.report(); r.down(1); r.touch(); r.glide(to: 2300, 2300); r.down(0); r.glide(to: 2600, 2600); r.lift(); r.up(0); r.up(1); r.report(); r.check()
        XCTAssertEqual(r.guide, Guide())
    }
}

/// Checks that `draws` is one press, a straight path at one pressure and one release.
func assertLine(_ r: Rig, _ a: CGPoint, _ b: CGPoint, file: StaticString = #filePath, line: UInt = #line) {
    let d = r.draws
    guard d.count >= 2, case let .button(.left, true, s, p, _) = d[0], case let .button(.left, false, e, _, _) = d[d.count - 1] else {
        return XCTFail("not a line\n\(r.dump)", file: file, line: line)
    }
    assertNear(s, a, 0.01, "line start", file: file, line: line); assertNear(e, b, 0.01, "line end", file: file, line: line)
    let len = max(hypot(b.x - a.x, b.y - a.y), 1e-9)
    for m in d[1..<(d.count - 1)] {
        guard case let .move(q, .left?, pr, _) = m else { XCTFail("unexpected \(m)", file: file, line: line); continue }
        XCTAssertEqual(pr, p, file: file, line: line)
        XCTAssertLessThan(abs((q.x - a.x) * (b.y - a.y) - (q.y - a.y) * (b.x - a.x)) / len, 0.01, "off the line", file: file, line: line)
    }
    XCTAssertGreaterThan(p, 0, file: file, line: line)
}

final class LineTests: XCTestCase {
    func testR14_wobblyStrokeBecomesOneLine() {
        for smoothing in [0, 1.0] {
            let r = Rig(tablet: [0: .straightLine]) { $0.smoothing = smoothing; $0.tapSteadiness = smoothing * 5 }
            r.report(1000, 1000); r.down(0); r.touch(); let a = r.here
            for i in 1...20 { r.report(1000 + i * 60, 1000 + i * 70 + (i % 2) * 200, raw: 1400 - i * 20) }
            XCTAssertEqual(r.draws, [], "nothing before the pen lifts")
            r.lift(); assertLine(r, a, r.here); r.up(0); r.check()
        }
    }
    func testR14_levelAndUpright() {
        for base in [0.0, 90, 180, 270] { for (off, exact) in [(0.0, true), (2, true), (-3, true), (3.4, true), (-5, false), (6, false), (45, false)] {
            let r = Rig(screen: CGRect(x: 0, y: 0, width: 4096, height: 4096), tablet: [0: .straightLine])
            r.report(2000, 2000); r.down(0); r.touch()
            let w = (base + off) * .pi / 180
            r.glide(to: 2000 + Int((1500 * cos(w)).rounded()), 2000 + Int((1500 * sin(w)).rounded())); r.lift()
            let a = r.draws.first!.point!, b = r.draws.last!.point!
            let level = Int(base) % 180 == 0
            let cross = level ? abs(a.y - b.y) : abs(a.x - b.x)
            if exact {
                XCTAssertEqual(cross, 0, accuracy: 0.0001, "\(base) + \(off)")
                XCTAssertEqual(level ? b.x : b.y, level ? r.here.x : r.here.y, accuracy: 5)
            } else { assertNear(b, r.here, 0.01, "\(base) + \(off)") }
            assertLine(r, a, b)
        } }
    }
    func testR14_twoLinesAndATap() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0)
        for _ in 0..<2 { r.clear(); r.touch(); let a = r.here; r.glide(to: r.x + 700, r.y + 900); r.lift(); assertLine(r, a, r.here); r.stay(0.7) }
        r.clear(); r.touch(); r.stay(0.05); r.lift(); assertLine(r, r.here, r.here)
    }
    func testR14_penLeavesInALine() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0); r.touch(); let a = r.here; r.glide(to: 2000, 2500); r.leave()
        r.check(); XCTAssertEqual(r.guide, Guide()); assertLine(r, a, r.here)
    }
    func testR14_twoLineButtons() {
        let r = Rig(tablet: [0: .straightLine, 1: .straightLine])
        r.report(1000, 1000); r.down(0); r.down(1); r.up(1); r.touch(); let a = r.here; r.glide(to: 2000, 2500)
        XCTAssertEqual(r.draws, [], "button 0 is still held"); r.lift(); assertLine(r, a, r.here)
    }

    func testR15_touchStartsTheHoldAction() {
        for a in [Action.straightLine, .fineArea] {
            let r = Rig(tablet: [0: K(1)], hold: [0: a])
            r.report(1000, 1000); r.down(0); r.stay(0.1); r.touch(); let p = r.here
            XCTAssertEqual(r.actions.map(\.1), [a])
            if a == .fineArea { XCTAssertNotNil(r.guide.area); assertNear(r.draws.first?.point, p, 0.01, "no jump") }
            r.glide(to: 1400, 1600, steps: 8)
            if a == .straightLine { XCTAssertEqual(r.draws, []) }
            r.up(0); r.glide(to: 1500, 1800, steps: 4); r.lift(); r.quiet(0.5)
            XCTAssertEqual(r.events.filter(\.isKey), [], "the short press must not come too"); r.check()
            XCTAssertEqual(r.actions.count, 1); XCTAssertEqual(r.guide, Guide())
            if a == .straightLine { assertLine(r, p, r.here) }
        }
    }
    func testR15_tipAlreadyDownIsNotATouch() {
        let r = Rig(tablet: [0: K(1)], hold: [0: .straightLine])
        r.report(1000, 1000); r.touch(); r.report(1100); r.down(0); r.glide(to: 1500, 1500, steps: 10); r.up(0)
        XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false)]); r.lift(); r.check()
    }

    func testR16_buttonComesUpInTheStroke() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0); r.touch(); let a = r.here; r.glide(to: 1500, 2000); r.up(0); r.glide(to: 2500, 1700)
        XCTAssertEqual(r.draws, []); r.lift(); assertLine(r, a, r.here)
        r.stay(0.7); r.clear(); r.touch(); XCTAssertFalse(r.draws.isEmpty, "the next stroke is normal"); r.lift(); r.check(finished: false)
    }
    func testR16_strokeBeganBefore() {
        for hold in [false, true] {
            let r = Rig(tablet: [0: hold ? K(1) : .straightLine], hold: hold ? [0: .straightLine] : [:])
            r.report(1000, 1000); r.touch(); r.glide(to: 1300, 1500); r.down(0); r.stay(0.4)
            let n = r.draws.count; r.glide(to: 1800, 1600, steps: 10)
            XCTAssertGreaterThanOrEqual(r.draws.count, n + 10); XCTAssertEqual(r.draws.last?.point, r.here)
            r.lift(); r.check(); r.clear(); r.touch(); r.glide(to: 2500, 3000); XCTAssertEqual(r.draws, [], "next stroke is a line")
            r.lift(); r.check(); r.up(0)
        }
    }
    func testR16_settingsChangeInTheLine() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0); r.touch(); let a = r.here; r.glide(to: 1500, 2000)
        r.set { $0.tabletButtons[0] = K(1) }; r.glide(to: 2500, 1700); r.up(0); r.lift(); r.check(); assertLine(r, a, r.here)
        XCTAssertEqual(r.events.filter(\.isKey), []); XCTAssertEqual(r.guide, Guide())
    }

    func testR17_guideFollowsAndGoes() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0); r.touch(); let a = r.here
        for i in 1...10 {
            r.report(1000 + i * 100, 1000 + i * 130)
            assertNear(r.guide.from, a); assertNear(r.guide.to, r.here)
        }
        r.up(0); r.report(2300, 2600); assertNear(r.guide.to, r.here)
        r.lift(); XCTAssertEqual(r.guide, Guide())
    }
    func testR17_guideShowsTheExactLine() {
        let r = Rig(tablet: [0: .straightLine])
        r.report(1000, 1000); r.down(0); r.touch(); r.glide(to: 3000, 1040)
        let g = r.guide; r.lift(); assertNear(r.draws.last?.point, g.to)
        XCTAssertEqual(g.from?.y, g.to?.y)
    }
}

final class FineTests: XCTestCase {
    func testR18_scaleAndNoJump() {
        for rotation in [0, 90, 180, 270] { for scale in [0.5, 1] { for keep in [false, true] {
            for (x, y) in [(2000, 2000), (300, 3900), (4096, 0), (0, 4096), (2048, 1300)] { for touching in [false, true] {
                let r = Rig(tablet: [0: .fineArea]) { $0.rotation = rotation; $0.areaScale = scale; $0.keepProportions = keep }
                r.report(x, y); if touching { r.touch() }
                let start = r.here; r.down(0); r.report()
                assertNear(r.events.last?.point, start, 0.01, "jump at start")
                guard let area = r.guide.area else { return XCTFail("no area") }
                XCTAssertEqual(area.width, 560, accuracy: 0.01); XCTAssertEqual(area.height, 350, accuracy: 0.01)
                XCTAssertTrue(screenA.insetBy(dx: -0.01, dy: -0.01).contains(area))
                r.report(1500, 2500)
                assertNear(r.events.last?.point, CGPoint(x: start.x + 0.35 * (r.here.x - start.x), y: start.y + 0.35 * (r.here.y - start.y)), 0.01, "35%")
                for (cx, cy) in [(0, 0), (4096, 0), (4096, 4096), (0, 4096)] {
                    r.report(cx, cy)
                    XCTAssertTrue(area.insetBy(dx: -0.01, dy: -0.01).contains(r.events.last!.point!), "\(r.events.last!) outside \(area)")
                }
                r.lift(); r.up(0); XCTAssertEqual(r.guide, Guide()); r.report(); assertNear(r.events.last?.point, r.here); r.check()
            } }
        } } }
    }
    func testR18_startsWithoutThePen() {
        let r = Rig(tablet: [0: .fineArea])
        r.down(0); r.quiet(0.1); r.report(500, 500); r.touch(); r.glide(to: 4096, 4096)
        guard let a = r.guide.area else { return XCTFail("no area") }
        XCTAssertEqual(a.width, 560, accuracy: 0.01); XCTAssertTrue(screenA.insetBy(dx: -0.01, dy: -0.01).contains(a))
        for p in r.draws.compactMap(\.point) { XCTAssertTrue(a.insetBy(dx: -0.01, dy: -0.01).contains(p)) }
        r.lift(); r.up(0); r.check()
    }
    func testR18_noJumpWithSmoothingInAStroke() {
        let r = Rig(tablet: [0: .fineArea]) { $0.smoothing = 1 }
        r.report(1000, 1000); r.touch(); r.glide(to: 2500, 2500); r.down(0)
        let before = r.draws.last!.point!; r.report()
        assertNear(r.draws.last?.point, before, 15.01); assertNear(r.draws.last?.point, r.here, 15.01)
        r.lift(); assertNear(r.draws.last?.point, r.here); r.up(0); r.check()
    }
    func testR18_nextScreenWhileHeld() {
        let r = Rig(tablet: [0: .fineArea, 1: .nextScreen])
        r.rec.onNext = { [unowned r] in r.engine.mapping = Mapping(settings: r.settings, screen: screenB) }
        r.report(); r.down(0); r.report(); r.down(1); r.up(1); r.clear(); r.report(2100, 2100); r.touch(); r.glide(to: 4096, 4096); r.lift()
        r.check([screenB])
        XCTAssertTrue(screenB.insetBy(dx: -0.01, dy: -0.01).contains(r.guide.area ?? .infinite), "\(r.guide)")
        r.up(0); XCTAssertEqual(r.guide, Guide())
    }

    func testR19_endsWithTheTipDown() {
        for hold in [false, true] {
            let r = Rig(tablet: [0: hold ? K(1) : .fineArea], hold: hold ? [0: .fineArea] : [:])
            r.report(); let a = r.here; r.down(0); r.touch(); r.glide(to: 3000, 2800)
            let end = CGPoint(x: a.x + 0.35 * (r.here.x - a.x), y: a.y + 0.35 * (r.here.y - a.y))
            r.up(0); r.report(); r.check(); assertNear(r.draws.last?.point, end, 0.01, "stroke end")
            r.clear(); r.glide(to: 3300, 3300); r.lift(); XCTAssertEqual(r.draws, [])
            r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check()
        }
    }
    func testR19_strokeBeganBeforeFineWriting() {
        let r = Rig(tablet: [0: .fineArea])
        r.report(); r.touch(); r.glide(to: 2300, 2300); r.down(0); r.glide(to: 2600, 2600); r.up(0); r.report(); r.check()
        r.clear(); r.glide(to: 3000, 3000); XCTAssertEqual(r.draws, [])
    }
    func testR19_twoFineButtons() {
        let r = Rig(tablet: [0: .fineArea, 1: .fineArea])
        r.report(); r.down(0); r.down(1); r.touch(); r.up(1); r.glide(to: 2300, 2300)
        XCTAssertNotNil(r.guide.area, "button 0 is still held"); XCTAssertEqual(r.draws.count { if case .button = $0 { true } else { false } }, 1)
        r.up(0); XCTAssertNil(r.guide.area); r.lift(); r.check()
    }

    func testR20_lineInFineWriting() {
        for order in [[0, 1], [1, 0]] {
            let r = Rig(tablet: [0: .fineArea, 1: .straightLine])
            r.report(); let a = r.here; for s in order { r.down(s) }
            r.touch(); r.glide(to: 3000, 3500); XCTAssertEqual(r.draws, []); XCTAssertNotNil(r.guide.area); XCTAssertNotNil(r.guide.to)
            r.lift(); assertLine(r, a, CGPoint(x: a.x + 0.35 * (r.here.x - a.x), y: a.y + 0.35 * (r.here.y - a.y)))
            for s in order { r.up(s) }; r.check(); XCTAssertEqual(r.guide, Guide())
        }
    }
    func testR20_fineEndsInTheLine() {
        let r = Rig(tablet: [0: .fineArea, 1: .straightLine])
        r.report(); let a = r.here; r.down(0); r.down(1); r.touch(); r.glide(to: 3000, 3500)
        let b = CGPoint(x: a.x + 0.35 * (r.here.x - a.x), y: a.y + 0.35 * (r.here.y - a.y))
        r.up(0); r.report(); assertLine(r, a, b); XCTAssertEqual(r.guide, Guide())
        r.clear(); r.glide(to: 2000, 1000); r.lift(); XCTAssertEqual(r.draws, []); r.up(1); r.check()
    }
    func testR20_fineStartsInTheLine() {
        let r = Rig(tablet: [0: .fineArea, 1: .straightLine])
        r.report(1000, 1000); let a = r.here; r.down(1); r.touch(); r.glide(to: 2000, 2500); let m = r.here; r.down(0); r.report()
        assertNear(r.guide.to, m); r.glide(to: 2400, 2700); r.lift()
        assertLine(r, a, CGPoint(x: m.x + 0.35 * (r.here.x - m.x), y: m.y + 0.35 * (r.here.y - m.y))); r.up(0); r.up(1); r.check()
    }
    func testR20_lineButtonComesUpFirst() {
        let r = Rig(tablet: [0: .fineArea, 1: .straightLine])
        r.report(); let a = r.here; r.down(0); r.down(1); r.touch(); r.glide(to: 2500, 3000); r.up(1); r.glide(to: 3000, 3500); XCTAssertEqual(r.draws, [])
        r.lift(); assertLine(r, a, CGPoint(x: a.x + 0.35 * (r.here.x - a.x), y: a.y + 0.35 * (r.here.y - a.y))); r.up(0); r.check()
    }
    func testR20_nextScreenInAStroke() {
        for mode in [[], [0], [1], [0, 1]] {
            let r = Rig(tablet: [0: .fineArea, 1: .straightLine, 2: .nextScreen])
            r.rec.onNext = { [unowned r] in r.engine.mapping = Mapping(settings: r.settings, screen: screenB) }
            r.report(3500, 3000); for s in mode { r.down(s) }; r.touch(); r.glide(to: 3000, 3500); r.down(2); r.up(2); r.glide(to: 1000, 500); r.lift()
            r.check([screenA, screenB])
            for s in mode { r.up(s) }; r.stay(0.7); r.clear(); r.touch(); r.glide(to: 1500, 1500); r.lift(); r.check([screenB])
            assertNear(r.draws.last?.point, r.here, 0.01, "\(mode)"); XCTAssertEqual(r.guide, Guide())
        }
    }
}
