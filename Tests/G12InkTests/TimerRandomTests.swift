import XCTest
import G12Core

/// Rule 27: a run that calls `tick` only while `needsTick` is true does the same as a run that always ticks.
/// Also rules 1, 2 and 26 with bouncing buttons. The buttons, the pen and drawing are all in use.
final class TimerRandomTests: XCTestCase {
    typealias Op = RandomInkTests.Op
    static func bouncing(_ ops: [Op], seed: UInt64) -> [Op] {
        var g = Gen(seed: seed)
        return ops.flatMap { op -> [Op] in
            var out = [op]
            switch op {
            case .button: for _ in 0..<(g.int(3)) { out += [.wait(Double(1 + g.int(12)) / 1000), op, .wait(Double(1 + g.int(12)) / 1000), op] }
            case .penButton: if g.int(2) == 0 { out += [.penButton(g.int(3)), op] }
            default: break
            }
            return out
        }
    }
    static func play(_ ops: [Op], gated: Bool, check: Bool) -> (Rig, String?) {
        let r = Rig(); r.settles = false; r.gated = gated
        var screen = screenA, c = Checker(), switched = false
        func remap() { r.engine.mapping = Mapping(settings: r.settings, screen: screen) }
        r.rec.onNext = { screen = screen == screenA ? screenB : screenA; switched = true; remap() }
        for op in ops + [.wait(0.35), .wait(2)] {
            let n = r.events.count; switched = false; var penOnly = false
            switch op {
            case let .pen(x, y, raw): r.report(x, y, raw: raw); penOnly = true
            case let .button(s): if r.slots.contains(s) { r.up(s) } else { r.down(s) }
            case let .penButton(p): r.pen = p; r.report()
            case let .wait(s): r.quiet(s)
            case let .stay(s): r.stay(s); penOnly = true
            case .reset: r.engine.reset(); if check, r.engine.needsTick { return (r, "R27 needsTick after reset") }
            case .stop: r.engine.stopDrawing()
            case .disconnect: r.engine.disconnect(); if check, r.engine.needsTick, !r.engine.drawing || !r.strokes.contains(where: { $0.tool == .fading }) { return (r, "R27 needsTick after disconnect") }
            case let .choose(g, i): _ = r.choose(g, i)
            case let .settings(s): r.settings = RandomInkTests.settings(s); r.engine.settings = r.settings; remap()
            case let .screen(b): screen = b ? screenB : screenA; remap()
            case let .identifying(b): r.engine.identifying = b
            }
            guard check else { continue }
            if let e = c.feed(r.events, screens: [screenA, screenB]) { return (r, e) }
            if case let .wait(s) = op, s >= 0.35, !r.strokes.contains(where: { $0.tool == .fading }) || s >= 2 || !r.engine.drawing, r.engine.needsTick { return (r, "R27 needsTick is true after \(s) s of quiet") }
            if penOnly, !switched {
                let box = screen.insetBy(dx: -0.001, dy: -0.001)
                for e in r.events[n...] {
                    switch e {
                    case .prox(false, _), .button(_, false, _, _, _): break
                    case .button(.right, _, _, _, _), .button(.middle, _, _, _, _): break     // a tablet button, before the pen moved the cursor
                    default: if let p = e.point, !box.contains(p), !(p.x <= box.maxX && p.y <= box.maxY && p.x >= box.minX && p.y >= box.minY) { return (r, "R26 on the old screen: \(e)") }
                    }
                }
            }
        }
        return (r, r.idleTick.map { "R27 \($0)" })
    }
    /// The engine does not always give the same result for the same input (testR10_sameInputGivesTheSameResult). So after a
    /// difference, 80 runs of each kind are collected, and it counts only if no result is common to both kinds.
    static var unstable = 0
    static func run(_ ops: [Op]) -> String? {
        guard let first = compare(ops) else { return nil }
        guard first.contains("differ") else { return first }
        func result(_ gated: Bool) -> String {
            let r = play(ops, gated: gated, check: false).0
            return "\(r.events)|\(r.pressed.map { $0.sorted() })|\(r.actions.map(\.1))|\(r.guides)|\(r.drawings)|\(r.sheets.map { $0.0.strokes.map(\.points.count) })|\(r.engine.bounces)"
        }
        var always = Set<String>(), gated = Set<String>()
        for _ in 0..<80 { always.insert(result(false)); gated.insert(result(true)); if !always.isDisjoint(with: gated) { unstable += 1; return nil } }
        return first
    }
    static func compare(_ ops: [Op]) -> String? {
        let (a, e) = play(ops, gated: false, check: true); if let e { return e }
        let (b, _) = play(ops, gated: true, check: false)
        if a.events != b.events {
            let i = zip(a.events, b.events).enumerated().first { $1.0 != $1.1 }?.offset ?? min(a.events.count, b.events.count)
            return "R27 events differ at \(i): always \(a.events.dropFirst(i).prefix(2)), gated \(b.events.dropFirst(i).prefix(2))"
        }
        if a.pressed != b.pressed || a.actions.map(\.1) != b.actions.map(\.1) || a.guides != b.guides || a.drawings != b.drawings || a.wheels != b.wheels { return "R27 callbacks differ" }
        if a.sheets.count != b.sheets.count || zip(a.sheets, b.sheets).contains(where: { $0.0.strokes != $1.0.strokes }) { return "R27 sheets differ" }
        if a.engine.bounces != b.engine.bounces { return "R27 bounces differ" }
        return nil
    }
    func testR27_gatedTicksGiveTheSameEvents() {
        var found: [String: Int] = [:], bounces = 0
        for seed in 1...2500 as ClosedRange<UInt64> {
            var ops = RandomInkTests.ops(seed, liftBeforeReset: false); if seed % 2 == 0 { ops = Self.bouncing(ops, seed: seed) }
            if seed % 50 == 0 { bounces += Self.play(ops, gated: false, check: false).0.engine.bounces }
            guard let e = Self.run(ops) else { continue }
            let kind = String(e.prefix(16)); found[kind, default: 0] += 1; if found[kind]! > 1 { continue }
            let small = shrink(ops) { Self.run($0)?.hasPrefix(kind) == true }
            let used = small.compactMap { if case let .settings(s) = $0 { RandomInkTests.settings(s) } else { nil } }.map { s in [1, 2, 9, 11, 0].map { "\($0): \(s.tabletButtons[$0].title)/\(s.holdButtons[$0].title)" }.joined(separator: ", ") + " pen \(s.penButtons.map(\.title))" }
            XCTFail("seed \(seed): \(Self.run(small) ?? e)\n\(small.map { "\($0)" }.joined(separator: "\n"))\n\(used)")
        }
        print("timer failures by kind", found, "bounces in the sample", bounces, "unstable sequences", Self.unstable); XCTAssertGreaterThan(bounces, 20)
    }

    func testR27_fadingInkNeedsTicks() {
        let r = Rig.drawing(); XCTAssertTrue(r.engine.needsTick, "the pen is near")
        r.press(slot(.ink(.fading))); r.touch(); r.glide(to: 2000, 2000); r.lift(); r.quiet(0.4); XCTAssertFalse(r.engine.inRange); XCTAssertTrue(r.engine.needsTick, "ink fades")
        r.quiet(InkSheet.fadeTime); XCTAssertEqual(r.strokes, []); XCTAssertFalse(r.engine.needsTick); XCTAssertTrue(r.engine.drawing)
        r.press(slot(.ink(.pen))); r.report(1500, 1500); r.stroke(to: 2000, 2100); r.quiet(0.4); XCTAssertFalse(r.engine.needsTick, "other ink does not fade"); XCTAssertEqual(r.strokes.count, 1)
        r.press(slot(.ink(.fading))); r.report(900, 900); r.stroke(to: 1200, 2100); r.quiet(0.4); r.engine.stopDrawing(); XCTAssertFalse(r.engine.needsTick, "drawing ended, so nothing fades"); XCTAssertNil(r.idleTick)
    }
    func testR26_newScreenEndsTheStrokeOnTheSheet() {
        for line in [false, true] {
            let r = Rig.drawing { $0.smoothing = 1 }; if line { r.down(slot(.straightLine, hold: true)); r.stay(0.4) }
            r.touch(); let a = r.here; r.glide(to: 1800, 2200); let end = r.here; r.engine.mapping = Mapping(settings: r.settings, screen: screenB); r.report(1900, 2300); r.glide(to: 2500, 2500)
            XCTAssertEqual(r.strokes.count, 1); XCTAssertNotNil(r.strokes.first?.endedAt); assertNear(r.strokes.first?.points.first?.at, a); assertNear(r.strokes.first?.points.last?.at, end, 0.01, "line \(line)"); XCTAssertEqual(r.guide, Guide())
            r.lift(); r.touch(); r.glide(to: 1000, 1000); r.lift(); XCTAssertEqual(r.strokes.count, 2); assertNear(r.strokes.last?.points.last?.at, r.here); r.assertQuiet(); XCTAssertTrue(r.engine.drawing)
        }
    }
    /// Three buttons down for more than 0.3 s: each must give its hold action, in the same way each time.
    func testR10_sameInputGivesTheSameResult() {
        var results: [String: Int] = [:]
        for _ in 0..<40 {
            let r = Rig(tablet: [0: K(1), 1: K(2), 2: K(3)], hold: [0: K(11), 1: K(12), 2: D]); r.down(0); r.down(1); r.down(2); r.quiet(0.4)
            results["\(r.events), actions of buttons \(r.actions.map(\.0))", default: 0] += 1; r.check()
        }
        XCTAssertEqual(results.count, 1, "different results for the same input: \(results)")
    }
    func testR23_bounceOnTheDrawButton() {
        let r = Rig(tablet: [0: D]); r.settles = false; r.down(0); for _ in 0..<3 { r.quiet(0.002); r.up(0); r.quiet(0.002); r.down(0) }
        r.quiet(0.1); r.up(0); r.quiet(0.002); r.down(0); r.quiet(0.002); r.up(0); r.quiet(0.5); XCTAssertEqual(r.drawings, [true]); XCTAssertEqual(r.engine.bounces, 4)
    }
}
