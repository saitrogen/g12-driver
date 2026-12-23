import XCTest
import G12Core

/// Rule 23 for one button. The caller ticks the model at least as often as the engine.
struct Debounce {
    var on = false, raw = false, changedAt = -1.0, bounces = 0
    mutating func time(_ t: Double) -> Bool { if raw != on, t - changedAt >= 0.025 { on = raw; changedAt = t; return true }; return false }
    mutating func input(_ new: Bool, _ t: Double) -> Bool { if raw != on, new == on { bounces += 1 }; raw = new; return time(t) }
}

final class BounceTests: XCTestCase {
    private func rig(hold: Bool = false) -> Rig { let r = Rig(tablet: [0: K(1), 1: K(2)], hold: hold ? [0: K(3)] : [:], penButtons: [K(8), K(9)]); r.settles = false; return r }

    func testR23_firstChangeActsAtOnceAndBouncesDoNothing() {
        for near in [false, true] {
            let r = rig(); if near { r.report() }
            r.down(0); XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true)])
            for _ in 0..<4 { r.quiet(0.001); r.up(0); r.quiet(0.001); r.down(0) }
            r.quiet(0.2); XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true)]); XCTAssertEqual(r.pressed, [[0]]); XCTAssertEqual(r.engine.bounces, 4)
            r.up(0); XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false)], "after a rest the change acts at once")
            r.quiet(0.003); r.down(0); r.quiet(0.003); r.up(0); r.quiet(0.2); XCTAssertEqual(r.events.filter(\.isKey).count, 2); XCTAssertEqual(r.pressed, [[0], []]); XCTAssertEqual(r.engine.bounces, 5); XCTAssertEqual(r.actions.count, 1)
        }
    }
    func testR23_quickTapEndsAfter25ms() {
        for byReport in [false, true] {
            let r = rig(); r.autoTick = false; r.report(); r.down(0); let t = r.t; r.quiet(0.009); r.up(0); XCTAssertEqual(r.events.filter(\.isKey).count, 1)
            func at(_ d: Double) { if byReport { r.t = t + d - 0.006; r.report(r.x + 1) } else { r.engine.tick(at: t + d) } }
            at(0.022); XCTAssertEqual(r.events.filter(\.isKey).count, 1, "22 ms"); at(0.0255); XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(1, 0, false)], "25.5 ms"); XCTAssertEqual(r.pressed, [[0], []]); XCTAssertEqual(r.engine.bounces, 0)
        }
    }
    func testR23_eachButtonAlone() {
        let r = rig(); r.report(); r.down(0); r.down(1); r.pen = 1; r.report()
        XCTAssertEqual(r.events.filter(\.isKey), [.key(1, 0, true), .key(2, 0, true), .key(8, 0, true)])
        r.quiet(0.05); r.up(0); r.up(1); r.pen = 0; r.report(); XCTAssertEqual(r.events.filter(\.isKey).suffix(3), [.key(1, 0, false), .key(2, 0, false), .key(8, 0, false)])
    }
    func testR23_penButton() {
        let r = rig(); r.report(); r.pen = 1; r.report(); r.pen = 0; r.report(); r.pen = 1; r.report(); r.stay(0.1); XCTAssertEqual(r.events.filter(\.isKey), [.key(8, 0, true)])
        r.pen = 0; r.report(); XCTAssertEqual(r.events.filter(\.isKey).count, 2); r.pen = 1; r.report(); r.pen = 0; r.report(); r.stay(0.1); XCTAssertEqual(r.pressed, [[101], []])
        r.pen = 1; r.report(); r.pen = 0; r.report(); r.stay(0.05); XCTAssertEqual(r.pressed, [[101], [], [101], []], "a quick real press ends after 25 ms"); XCTAssertEqual(r.engine.bounces, 0, "tablet buttons only")
    }
    func testR23_holdTimeCountsFromTheFirstChange() {
        for (up, key) in [(0.29, UInt16(1)), (0.34, 3)] {
            let r = rig(hold: true); r.down(0); let t = r.t; r.quiet(0.003); r.up(0); r.quiet(0.003); r.down(0); r.quiet(t + up - r.t - 0.001); r.up(0); r.quiet(0.002); r.down(0); r.quiet(0.002); r.up(0); r.quiet(0.6)
            XCTAssertEqual(r.events, [.key(key, 0, true), .key(key, 0, false)], "up after \(up)"); XCTAssertEqual(r.actions.count, 1)
        }
    }
    func testR23_aWaitingReleaseIsNoHold() {
        let r = rig(hold: true); r.down(0); r.quiet(0.01); r.up(0); r.quiet(1); XCTAssertEqual(r.events, [.key(1, 0, true), .key(1, 0, false)])
    }
    func testR23_identifyingToo() {
        let r = rig(); r.engine.identifying = true; r.down(0); r.quiet(0.002); r.up(0); r.quiet(0.002); r.down(0); r.quiet(0.1); r.up(0); r.quiet(0.1); XCTAssertEqual(r.pressed, [[0], []]); XCTAssertEqual(r.events, [])
    }
    func testR25_waitingChangeAtReset() {
        for up in [true, false] {
            let r = rig(hold: true); if !up { r.down(0); r.quiet(0.1); r.up(0); r.clear() }
            if up { r.down(0); r.quiet(0.005); r.up(0) } else { r.quiet(0.005); r.down(0) }
            r.engine.reset(); r.check(finished: false); let n = r.events.count, p = r.pressed.count; r.quiet(0.5)
            XCTAssertEqual(r.events.count, n, r.dump); XCTAssertEqual(r.pressed.count, p); XCTAssertFalse(r.engine.needsTick)
        }
    }
    func testR25_penButtonWhenThePenLeaves() {
        let r = rig(); r.autoTick = false; r.pen = 1; r.report(); r.stay(0.05); r.quiet(0.101); r.engine.tick(at: r.t); XCTAssertEqual(r.pressed, [[101], []], "released at once"); r.check()
        r.report(r.x + 5); XCTAssertEqual(r.pressed, [[101], [], [101]], "the next press acts at once"); r.autoTick = true; r.leave(); r.check()
    }
    func testR25_penLeavesWhileAPenChangeWaits() {
        let r = rig(); r.report(); r.pen = 1; r.report(); r.pen = 2; r.report(); r.pen = 0; r.report(); r.leave(); r.quiet(0.3); r.check(); XCTAssertEqual(r.pressed.last, [])
    }

    /// Bouncing buttons against the model: `onPressed`, `bounces`, and one complete short or hold action for each press.
    func testR23_randomAgainstAModel() {
        for seed in 1...1500 as ClosedRange<UInt64> {
            var g = Gen(seed: seed)
            let r = Rig(tablet: [0: K(1), 1: K(2), 2: K(3)], hold: [0: K(11), 1: K(12)], penButtons: [K(8), K(9)]); r.settles = false; r.autoTick = false
            var model = [Debounce](repeating: Debounce(), count: 3), t = r.t, want: [Set<Int>] = [], since = [0.0, 0, 0], keys: [[Set<UInt16>]] = [[], [], []], nextTick = t, state = Set<Int>()
            func changed(_ b: Int, _ now: Double) {
                if model[b].on { state.insert(b); since[b] = now } else {
                    state.remove(b); let d = now - since[b], short = UInt16(b + 1), hold = UInt16(b + 11)
                    keys[b].append(b == 2 || d < 0.299 ? [short] : d > 0.301 ? [hold] : [short, hold])
                }
                want.append(state)
            }
            func tick(_ now: Double) { for b in 0..<3 where model[b].time(now) { changed(b, now) }; r.engine.tick(at: now) }
            func advance(_ d: Double) { while nextTick < t + d { tick(nextTick); nextTick += 0.025 }; t += d; tick(t); r.t = t }
            for _ in 0..<60 {
                switch g.int(10) {
                case 0..<6:
                    let b = g.int(3); advance(Double(1 + g.int(30)) / 1000 + 0.0003)
                    r.slots.formSymmetricDifference([b]); r.t = t; r.engine.handle(Report(bytes(x: r.x, y: r.y, raw: r.raw, slots: r.slots))!, at: t)
                    if model[b].input(r.slots.contains(b), t) { changed(b, t) }
                case 6..<8: advance(Double(g.int(400)) / 1000 + 0.0007)
                default: advance(0.006); r.x += 1; r.engine.handle(Report(bytes(x: r.x, y: r.y, raw: r.raw, slots: r.slots))!, at: t)
                }
            }
            advance(0.5)
            for b in r.slots.sorted() { r.slots.remove(b); advance(0.03); r.engine.handle(Report(bytes(x: r.x, y: r.y, raw: r.raw, slots: r.slots))!, at: t); if model[b].input(false, t) { changed(b, t) } }
            advance(0.5)
            guard r.pressed == want else { return XCTFail("seed \(seed): pressed\n\(r.pressed)\nexpected\n\(want)") }
            guard r.engine.bounces == model.map(\.bounces).reduce(0, +) else { return XCTFail("seed \(seed): bounces \(r.engine.bounces), expected \(model.map(\.bounces))") }
            for b in 0..<3 {
                let mine: Set<UInt16> = [UInt16(b + 1), UInt16(b + 11)]
                let e = r.events.compactMap { ev -> (UInt16, Bool)? in if case let .key(k, _, d) = ev, mine.contains(k) { (k, d) } else { nil } }
                guard e.count == 2 * keys[b].count else { return XCTFail("seed \(seed): button \(b) \(e), expected \(keys[b])") }
                for (i, k) in keys[b].enumerated() where !(e[2 * i].1 && !e[2 * i + 1].1 && e[2 * i].0 == e[2 * i + 1].0 && k.contains(e[2 * i].0)) { return XCTFail("seed \(seed): button \(b) press \(i): \(e[2 * i]) \(e[2 * i + 1]), expected \(k)") }
            }
        }
    }
    /// All actions, resets, settings and screens with bouncing buttons: rules 1-4 of the older random test.
    func testR23_randomInvariantsWithBounces() {
        for seed in 1...3000 as ClosedRange<UInt64> {
            var g = Gen(seed: seed &* 77)
            let ops = RandomTests.ops(seed, upBeforeReset: false).flatMap { op -> [Op] in
                switch op {
                case .button, .penButton: return [op] + (0..<g.int(3)).flatMap { _ -> [Op] in if case .button = op { return [.wait(Double(1 + g.int(9)) / 1000), op, .wait(Double(1 + g.int(9)) / 1000), op] } else { return [.penButton(g.int(3)), op] } }
                default: return [op]
                }
            }
            if let e = RandomTests.run(ops, syncScreen: seed % 2 == 0, endWithReset: seed % 3 == 0) {
                let small = RandomTests.shrink(ops) { RandomTests.run($0, syncScreen: seed % 2 == 0, endWithReset: seed % 3 == 0) != nil }
                var log = ""; let why = RandomTests.run(small, syncScreen: seed % 2 == 0, endWithReset: seed % 3 == 0) { log += $0 + "\n" }
                return XCTFail("seed \(seed): \(why ?? e)\n\(log)")
            }
        }
    }
}

final class ScreenTests: XCTestCase {
    private func ups(_ r: Rig) -> [CGPoint] { r.events.compactMap { if case let .button(.left, false, p, _, _) = $0 { p } else { nil } } }
    func testR26_strokeEndsOnTheOldScreen() {
        for a in [Action.none, .straightLine, .fineArea] { for smoothing in [0, 1.0] {
            let r = Rig(tablet: [0: a]) { $0.smoothing = smoothing }; r.report(1000, 1000); let s = r.here; if a != .none { r.down(0) }; r.touch(); r.glide(to: 1900, 1500)
            let h = r.here, end = a == .fineArea ? CGPoint(x: s.x + 0.35 * (h.x - s.x), y: s.y + 0.35 * (h.y - s.y)) : h
            r.engine.mapping = Mapping(settings: r.settings, screen: screenB); r.report(1910, 1500)
            XCTAssertEqual(ups(r).count, 1, "\(a)"); assertNear(ups(r).first, end, 0.01, "\(a), smoothing \(smoothing)"); assertNear(r.draws.first?.point, s); r.check([screenA, screenB]); XCTAssertNil(r.guide.from)
            r.clear(); r.glide(to: 2500, 2500); r.report(raw: 1465); r.report(raw: 1200); XCTAssertEqual(r.draws, []); r.up(0); r.lift(); r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check([screenB])
        } }
    }
    func testR26_thereAndBack() {
        let r = Rig(); r.report(); r.touch(); r.glide(to: 2300, 2300); r.engine.mapping = Mapping(settings: r.settings, screen: screenB); r.engine.mapping = Mapping(settings: r.settings, screen: screenA); r.glide(to: 2600, 2300)
        XCTAssertEqual(ups(r).count, 1); r.check(); r.lift(); r.touch(); XCTAssertEqual(r.draws.last?.point, r.here); r.lift(); r.check()
    }
    func testR26_otherChangesKeepTheStroke() {
        let r = Rig(); r.report(); r.touch(); r.glide(to: 2300, 2300)
        for change in [{ $0.areaScale = 0.7 }, { $0.reach = Reach(left: 100, right: 4000, top: 50, bottom: 3900) }, { $0.rotation = 180 }, { _ in }] as [(inout Settings) -> Void] {
            change(&r.settings); r.engine.settings = r.settings; r.engine.mapping = Mapping(settings: r.settings, screen: screenA); r.report(r.x + 10); XCTAssertEqual(ups(r).count, 0); assertNear(r.draws.last?.point, r.here)
        }
        r.lift(); r.check()
    }
    func testR26_whileHovering() {
        let r = Rig(); r.report(); r.engine.mapping = Mapping(settings: r.settings, screen: screenB); XCTAssertEqual(r.draws, []); r.report(2100); r.touch(); assertNear(r.draws.first?.point, r.here); r.lift(); r.check([screenA, screenB])
    }
}

final class TimerTests: XCTestCase {
    func testR27_whenTicksAreNeeded() {
        let r = Rig(tablet: [0: K(1), 1: K(2), 2: .rightClick, 3: .fineArea], hold: [1: K(3)]); XCTAssertFalse(r.engine.needsTick)
        for s in [0, 2, 3] { r.down(s); r.quiet(0.06); XCTAssertFalse(r.engine.needsTick, "button \(s) is only held"); r.up(s); r.quiet(0.06); XCTAssertFalse(r.engine.needsTick) }
        r.down(1); r.quiet(0.1); XCTAssertTrue(r.engine.needsTick, "waits for the hold time"); r.quiet(0.25); XCTAssertFalse(r.engine.needsTick, "the hold action runs"); r.up(1); r.quiet(0.06); XCTAssertFalse(r.engine.needsTick)
        r.settles = false; r.down(0); r.quiet(0.005); r.up(0); XCTAssertTrue(r.engine.needsTick, "a change waits"); r.quiet(0.06); XCTAssertFalse(r.engine.needsTick)
        r.report(2010); XCTAssertTrue(r.engine.needsTick, "the pen is near"); r.touch(); r.engine.reset(); XCTAssertFalse(r.engine.needsTick, "after reset"); r.report(2100); r.quiet(0.2); XCTAssertFalse(r.engine.needsTick); XCTAssertNil(r.idleTick)
    }
    func testR27_identifyingAndHoldButton() {
        let r = Rig(tablet: [1: K(2)], hold: [1: K(3)]); r.engine.identifying = true; r.down(1); r.quiet(0.4); XCTAssertFalse(r.engine.needsTick); r.up(1); r.quiet(0.1); XCTAssertFalse(r.engine.needsTick)
    }
}

/// "Within one point" is for x and for y, so 1.42 in distance.
final class ReachTests: XCTestCase {
    private func settings(_ reach: Reach, rotation: Int = 0, scale: Double = 1, keep: Bool = false) -> Settings { var s = Settings(); s.reach = reach; s.rotation = rotation; s.areaScale = scale; s.keepProportions = keep; return s }
    let some = [Reach(left: 100, right: 4000, top: 60, bottom: 3800), Reach(left: 400, right: 3696, top: 400, bottom: 3696), Reach(left: 0, right: 3700, top: 399, bottom: 4096)]
    func testR28_edgesOfTheScreen() {
        for reach in some {
            let m = Mapping(settings: settings(reach), screen: screenA)
            assertNear(m.point(x: reach.left, y: reach.top), CGPoint(x: 100, y: 50), 1.42); assertNear(m.point(x: reach.right, y: reach.bottom), CGPoint(x: 1700, y: 1050), 1.42)
            assertNear(m.point(x: (reach.left + reach.right) / 2, y: (reach.top + reach.bottom) / 2), CGPoint(x: 900, y: 550), 1)
            for (x, y) in [(0, 0), (4096, 4096), (0, 4096), (65535, 0)] {
                assertNear(m.point(x: x, y: y), m.point(x: min(max(x, reach.left), reach.right), y: min(max(y, reach.top), reach.bottom)), 0.01, "outside gives the edge")
            }
        }
    }
    func testR28_sameAsTheFullTablet() {
        for reach in some { for rotation in [0, 90, 180, 270] { for scale in [0.5, 1] { for keep in [false, true] {
            let a = Mapping(settings: settings(reach, rotation: rotation, scale: scale, keep: keep), screen: screenA), b = Mapping(settings: settings(.full, rotation: rotation, scale: scale, keep: keep), screen: screenA)
            for i in 0...8 { for j in 0...8 {
                let fx = Double(i) / 8, fy = Double(j) / 8
                let p = a.point(x: reach.left + Int((fx * Double(reach.right - reach.left)).rounded()), y: reach.top + Int((fy * Double(reach.bottom - reach.top)).rounded()))
                assertNear(p, b.point(x: Int(fx * 4096), y: Int(fy * 4096)), 1.5, "\(reach) rotation \(rotation) scale \(scale) keep \(keep)")
            } }
        } } } }
    }
    func testR28_fullChangesNothing() {
        XCTAssertEqual(Reach.full, Reach(left: 0, right: 4096, top: 0, bottom: 4096)); XCTAssertEqual(Settings().reach, .full)
        let m = Mapping(settings: settings(.full), screen: screenA); for v in stride(from: 0, through: 4096, by: 64) { assertNear(m.point(x: v, y: v), CGPoint(x: 100 + Double(v) / 4096 * 1600, y: 50 + Double(v) / 4096 * 1000), 1.42) }
    }
    func testR28_strokesUseIt() {
        let r = Rig { $0.reach = Reach(left: 200, right: 3900, top: 100, bottom: 3900) }; r.report(200, 100); r.touch(); r.report(3900, 3900); r.lift(); r.check()
        assertNear(r.draws.first?.point, CGPoint(x: 100, y: 50), 1.42); assertNear(r.draws.last?.point, CGPoint(x: 1700, y: 1050), 1.42)
    }
    func testR29_validValues() throws {
        for (key, good, bad) in [("left", [0, 200, 400], [-1, 401, 4096]), ("top", [0, 400], [-1, 401]), ("right", [3696, 4000, 4096], [3695, 4097, 0]), ("bottom", [3696, 4096], [3695, 4097])] {
            for (values, ok) in [(good, true), (bad, false)] { for v in values {
                var x = Reach.full
                switch key { case "left": x.left = v; case "right": x.right = v; case "top": x.top = v; default: x.bottom = v }
                XCTAssertEqual(x.isValid, ok, "\(key) \(v)")
                var s = Settings(); s.reach = x; var d = try json(Settings()), q = try XCTUnwrap(d["reach"] as? [String: Any]); q[key] = v; d["reach"] = q
                if ok { XCTAssertEqual(try decoded(d), s); XCTAssertEqual(try decoded(json(s)), s) } else { XCTAssertThrowsError(try decoded(d), "\(key) \(v)") }
            } }
        }
        var d = try json(Settings()); d["reach"] = nil; XCTAssertEqual(try decoded(d).reach, .full)
    }
}

final class MonitorTests: XCTestCase {
    private func rep(_ raw: Int = tip, x: Int = 2000, y: Int = 2000, slots: Set<Int> = []) -> Report { Report(bytes(x: x, y: y, raw: raw, slots: slots))! }
    func testR30_empty() {
        XCTAssertEqual(PenMonitor.period, 0.006); var m = PenMonitor()
        XCTAssertEqual(m.reports, 0); XCTAssertEqual(m.lost, 0); XCTAssertEqual(m.rate, 0); XCTAssertEqual(m.longestGap, 0); XCTAssertEqual(m.longestDelay, 0); XCTAssertEqual(m.averageDelay, 0); XCTAssertNil(m.hardest); XCTAssertNil(m.reach)
        m.add(rep(), at: 5, delay: 0.001); XCTAssertEqual(m.reports, 1); XCTAssertEqual(m.rate, 0); m.add(rep(), at: 6, delay: 0.001); XCTAssertEqual(m.rate, 0, "only a pause"); XCTAssertEqual(m.lost, 0); XCTAssertEqual(m.longestGap, 0)
        m.add(rep(), at: 6, delay: 0); XCTAssertTrue(m.rate.isFinite, "two reports at the same time")
    }
    func testR30_rateWithoutPauses() {
        for period in [0.004, 0.006, 0.0075] { for raw in [tip, hover] {
            var m = PenMonitor(), t = 100.0
            for _ in 0..<5 { for _ in 0..<200 { m.add(rep(raw), at: t, delay: 0); t += period }; t += 3 }
            XCTAssertEqual(m.rate, 1 / period, accuracy: 0.02 / period); XCTAssertEqual(m.reports, 1000)
        } }
    }
    func testR31_lostReports() {
        for (gap, lost) in [(0.006, 0), (0.0088, 0), (0.0095, 1), (0.012, 1), (0.018, 2), (0.0205, 2), (0.0215, 3), (0.06, 9), (0.0995, 16), (0.101, 0), (0.5, 0)] {
            var m = PenMonitor(); m.add(rep(), at: 10, delay: 0); m.add(rep(), at: 10 + gap, delay: 0)
            XCTAssertEqual(m.lost, lost, "\(gap)"); XCTAssertEqual(m.longestGap, gap > 0.1 ? 0 : gap, accuracy: 1e-6)
            for (a, b) in [(hover, hover), (hover, tip), (tip, hover), (1450, tip)] { m = PenMonitor(); m.add(rep(a), at: 10, delay: 0); m.add(rep(b), at: 10 + gap, delay: 0); XCTAssertEqual(m.lost, 0, "\(a) \(b) \(gap)"); XCTAssertEqual(m.longestGap, 0) }
        }
    }
    func testR32_boxPressureDelay() {
        var m = PenMonitor(); m.add(rep(hover, x: 300, y: 5000), at: 1, delay: 0.002); XCTAssertEqual(m.hardest, hover); XCTAssertEqual(m.reach, Reach(left: 300, right: 300, top: 4096, bottom: 4096))
        m.add(rep(700, x: 5000, y: 90), at: 1.006, delay: 0.010); m.add(rep(900, x: 200, y: 100), at: 1.012, delay: 0)
        XCTAssertEqual(m.hardest, 700); XCTAssertEqual(m.reach, Reach(left: 200, right: 4096, top: 90, bottom: 4096)); XCTAssertEqual(m.averageDelay, 0.004, accuracy: 1e-9); XCTAssertEqual(m.longestDelay, 0.010, accuracy: 1e-9)
    }
    func testR30to32_random() {
        for seed in 1...300 as ClosedRange<UInt64> {
            var g = Gen(seed: seed), m = PenMonitor(), t = 50.0, last: (Double, Int)?, n = 0, lost = 0, longest = 0.0, time = 0.0, steps = 0, hardest = Int.max, total = 0.0, worst = 0.0
            for _ in 0..<200 {
                let gap = [0.006, 0.006, 0.006, 0.0061, 0.0125, 0.019, 0.05, 0.2, 1][g.int(9)], raw = 700 + g.int(900), delay = Double(g.int(100)) / 10000; t += gap
                if let l = last, gap < 0.1 { time += gap; steps += 1; if l.1 < 1450, raw < 1450 { longest = max(longest, gap); if gap > 0.009 { lost += max(1, Int((gap / 0.006).rounded()) - 1) } } }
                m.add(rep(raw, x: g.int(4097), y: g.int(4097)), at: t, delay: delay); last = (t, raw); n += 1; hardest = min(hardest, raw); total += delay; worst = max(worst, delay)
            }
            XCTAssertEqual(m.reports, n); XCTAssertEqual(m.lost, lost, "seed \(seed)"); XCTAssertEqual(m.longestGap, longest, accuracy: 1e-6); XCTAssertEqual(m.rate, Double(steps) / time, accuracy: 0.02 * Double(steps) / time, "seed \(seed)")
            XCTAssertEqual(m.hardest, hardest); XCTAssertEqual(m.averageDelay, total / Double(n), accuracy: 1e-9); XCTAssertEqual(m.longestDelay, worst, accuracy: 1e-9)
        }
    }
    func testR30_recording() throws {
        var m = PenMonitor(); let all = try recording("taps"); for (t, b) in all { m.add(Report(b)!, at: t, delay: 0) }
        XCTAssertEqual(m.reports, all.count); XCTAssertEqual(m.rate, 170, accuracy: 10); XCTAssertEqual(m.hardest, all.map { Report($0.1)!.raw }.min())
    }
}
