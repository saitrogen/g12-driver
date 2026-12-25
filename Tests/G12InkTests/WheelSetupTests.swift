import XCTest
import G12Core

// Tests for rules 30-35 of docs/ink.md (the person's own wheel).

private typealias Grp = WheelSetup.Group
private let side = 1024.0     // four tablet steps are one screen point
private let screen = CGRect(x: 0, y: 0, width: side, height: side)

private func setup(_ change: (inout WheelSetup) -> Void) -> WheelSetup { var w = WheelSetup.standard; change(&w); return w }
private var all: [Grp] { WheelSetup.standard.groups }
private func same(_ a: Settings.ButtonSet, _ b: Settings.ButtonSet, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.penButtons, b.penButtons, msg, file: file, line: line); XCTAssertEqual(a.tabletButtons, b.tabletButtons, msg, file: file, line: line); XCTAssertEqual(a.holdButtons, b.holdButtons, msg, file: file, line: line)
}
private func json<T: Encodable>(_ v: T) throws -> [String: Any] { try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) as? [String: Any]) }
private func decode<T: Decodable>(_ type: T.Type, _ d: [String: Any]) throws -> T { try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: d)) }

extension Rig {
    /// Drawing is on, the pen hovers in the middle of the screen.
    fileprivate static func wheelRig(_ w: WheelSetup = .standard, at p: CGPoint = CGPoint(x: 512, y: 512)) -> Rig {
        let r = Rig(screen: screen, tablet: [0: D]) { $0.wheel = w }
        r.report(Int(p.x) * 4, Int(p.y) * 4); r.press(0); r.quiet(0.05); r.report(r.x + 4); r.report(r.x - 4); r.clear(); XCTAssertTrue(r.engine.drawing); return r
    }
    fileprivate func openWheel() { pen = 2; report(); XCTAssertNotNil(wheel) }
    fileprivate func releaseWheel() { pen = 0; report(); stay(0.04) }
    fileprivate func place(_ angle: Double, _ d: Double) -> CGPoint {
        let c = wheel?.center ?? .zero, a = angle * .pi / 180
        return CGPoint(x: c.x + d * sin(a), y: c.y - d * cos(a))
    }
    fileprivate func goTo(_ p: CGPoint) { report(Int((p.x * 4).rounded()), Int((p.y * 4).rounded())) }
    fileprivate func go(_ angle: Double, _ d: Double) { XCTAssertNotNil(wheel); goTo(place(angle, d)) }
}

final class WheelSetupTests: XCTestCase {
    // MARK: 30, 32

    func testI30_standard() {
        let w = WheelSetup.standard
        XCTAssertEqual(Settings().wheel, w); XCTAssertEqual(w.groups.map(\.kind), [.color, .tool, .shape, .width, .edit]); XCTAssertEqual(w.groups.map(\.title), ["Color", "Tool", "Shape", "Width", "Edit"]); XCTAssertEqual(w.groups.map(\.items), Wheel.groups.map(\.items))
        XCTAssertEqual([w.size, w.showTime, w.dwellTime, w.switchTime], [1, 0.12, 0.25, 0.1]); XCTAssertEqual(w.button, 102); XCTAssertTrue(w.isValid)
        XCTAssertEqual([w.deadZone, w.inner, w.outer], [24, 76, 150])
        XCTAssertEqual(WheelSetup.sizes, 0.7...1.5); XCTAssertEqual(WheelSetup.showTimes, 0...0.5); XCTAssertEqual(WheelSetup.dwellTimes, 0.1...1); XCTAssertEqual(WheelSetup.switchTimes, 0.1...0.5)
    }
    func testI32_angles() {
        func turn(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }
        for n in 1...5 {
            let w = setup { $0.groups = Array(all.prefix(n)) }
            for g in 0..<n {
                XCTAssertEqual(turn(w.angle(group: g), Double(g) * 360 / Double(n)), 0, accuracy: 1e-9, "\(n) groups")
                let count = w.groups[g].items.count, m = (count - 1) / 2
                for i in 0..<count { XCTAssertEqual(turn(w.angle(group: g, item: i), w.angle(group: g)), Double(abs(i - m)) * 30, accuracy: 1e-9, "\(n) groups, group \(g) item \(i) of \(count)") }
                for i in 1..<max(1, count) { XCTAssertEqual(turn(w.angle(group: g, item: i), w.angle(group: g, item: i - 1)), 30, accuracy: 1e-9) }
            }
        }
        for s in [0.7, 1.5] { let w = setup { $0.size = s }; XCTAssertEqual(w.deadZone, 24 * s, accuracy: 1e-9); XCTAssertEqual(w.inner, 76 * s, accuracy: 1e-9); XCTAssertEqual(w.outer, 150 * s, accuracy: 1e-9) }
    }

    // MARK: 33

    private var valid: [(String, WheelSetup)] {
        var list: [(String, WheelSetup)] = [("standard", .standard), ("one item", setup { $0.groups = [Grp(.edit, [D])] }),
                                            ("reversed", setup { $0.groups = all.reversed().map { Grp($0.kind, $0.items.reversed()) } }),
                                            ("low", setup { $0.size = 0.7; $0.showTime = 0; $0.dwellTime = 0.1; $0.switchTime = 0.1 }),
                                            ("high", setup { $0.size = 1.5; $0.showTime = 0.5; $0.dwellTime = 1; $0.switchTime = 0.5 })]
        for b in WheelSetup.buttons { list.append(("button \(b)", setup { $0.button = b })) }
        return list
    }
    private var invalid: [(String, WheelSetup)] {
        var list: [(String, WheelSetup)] = [
            ("no group", setup { $0.groups = [] }), ("a kind twice", setup { $0.groups = [all[0], all[0]] }), ("six groups", setup { $0.groups = all + [all[2]] }),
            ("empty group", setup { $0.groups[1].items = [] }), ("item of another kind", setup { $0.groups = [Grp(.color, [.ink(.red), .ink(.pen)])] }),
            ("an item twice", setup { $0.groups = [Grp(.color, [.ink(.red), .ink(.red)])] }), ("no ink item", setup { $0.groups = [Grp(.edit, [.none])] }),
            ("a key", setup { $0.groups = [Grp(.tool, [K(1)])] }), ("the wheel in the wheel", setup { $0.groups = [Grp(.edit, [.wheel])] })]
        for v in [0.69, 1.51, 0, -1] { list.append(("size \(v)", setup { $0.size = v })) }
        for v in [-0.01, 0.51] { list.append(("showTime \(v)", setup { $0.showTime = v })) }
        for v in [0.09, 1.01] { list.append(("dwellTime \(v)", setup { $0.dwellTime = v })) }
        for v in [0.09, 0.51] { list.append(("switchTime \(v)", setup { $0.switchTime = v })) }
        for b in [-1, 12, 100, 103] + (0..<12).filter({ Settings.inkSet.holdButtons[$0] != .none }) { list.append(("button \(b)", setup { $0.button = b })) }
        return list
    }
    func testI33_validSurvivesSaving() throws {
        for (name, w) in valid {
            XCTAssertTrue(w.isValid, name); XCTAssertEqual(try JSONDecoder().decode(WheelSetup.self, from: JSONEncoder().encode(w)), w, name)
            var s = Settings(); s.wheel = w; let t = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)); XCTAssertEqual(t.wheel, w, name); XCTAssertEqual(t, s, name)
        }
    }
    func testI33_invalidSettingsDoNotLoad() throws {
        for (name, w) in invalid {
            XCTAssertFalse(w.isValid, name); var s = Settings(); s.wheel = w; let data = try JSONEncoder().encode(s)
            XCTAssertThrowsError(try JSONDecoder().decode(Settings.self, from: data), name)
        }
    }
    func testI33_invalidWheelAloneDoesNotLoad() throws {
        for (name, w) in invalid { let data = try JSONEncoder().encode(w); XCTAssertThrowsError(try JSONDecoder().decode(WheelSetup.self, from: data), name) }
    }
    func testI33_missingValuesGetTheStandardOnes() throws {
        let other = setup { $0.groups = [Grp(.width, [.ink(.thick)]), Grp(.color, [.ink(.blue), .ink(.red)])]; $0.size = 1.3; $0.showTime = 0.4; $0.dwellTime = 0.7; $0.switchTime = 0.3; $0.button = 101 }
        var s = Settings(); s.wheel = other
        var d = try json(s); d["wheel"] = nil; XCTAssertEqual(try decode(Settings.self, d).wheel, .standard, "no wheel")
        d["wheel"] = [String: Any](); XCTAssertEqual(try decode(Settings.self, d).wheel, .standard, "empty wheel")
        XCTAssertEqual(try decode(WheelSetup.self, [:]), .standard)
        let full = try json(other), standard = try json(WheelSetup.standard)
        XCTAssertEqual(full.keys.count, 6, "\(full.keys)")
        for key in full.keys {
            var one = full; one[key] = nil; var mixed = full; mixed[key] = standard[key]; let want = try decode(WheelSetup.self, mixed)
            XCTAssertNotEqual(want, other, key); XCTAssertEqual(try decode(WheelSetup.self, one), want, "without \(key)")
            var d = try json(s); d["wheel"] = one; XCTAssertEqual(try decode(Settings.self, d).wheel, want, "settings without \(key)")
        }
    }

    // MARK: 34, 35

    func testI34_buttons() {
        let free = (0..<12).filter { Settings.inkSet.holdButtons[$0] == .none }
        XCTAssertEqual(WheelSetup.buttons.sorted(), free + [101, 102]); XCTAssertFalse(free.isEmpty)
    }
    func testI34_inkButtons() {
        let base = Settings.inkSet
        for b in WheelSetup.buttons {
            var s = Settings(); s.wheel.button = b; var want = base
            if b == 101 { want.penButtons = [base.penButtons[1], base.penButtons[0]] }
            else if b < 100 { want.holdButtons[b] = .wheel; want.penButtons[1] = .ink(.redo) }
            same(s.inkButtons, want, "button \(b)")
            XCTAssertTrue((s.inkButtons.tabletButtons + s.inkButtons.holdButtons).contains(D), "\(b): a tablet button ends drawing")
        }
    }
    func testI35_eachButtonOpensTheWheelAndDrawingCanEnd() {
        for b in WheelSetup.buttons {
            // A wheel without the end of drawing.
            let r = Rig.wheelRig(setup { $0.button = b; $0.groups = [Grp(.color, [.ink(.blue), .ink(.green)])] }), set = r.settings.inkButtons
            if b > 100 { r.pen = b - 100; r.report() } else { r.down(b); r.stay(0.4) }
            guard r.wheel != nil else { XCTFail("button \(b) opens no wheel"); continue }
            r.go(r.wheel!.setup.angle(group: 0, item: 1), 100); XCTAssertEqual(r.wheel?.action, .ink(.green), "\(b)")
            if b > 100 { r.pen = 0; r.report() } else { r.up(b) }
            r.stay(0.05); XCTAssertNil(r.wheel); XCTAssertEqual(r.ink.color, .green, "button \(b)")
            if let s = set.tabletButtons.firstIndex(of: D) { r.press(s) }
            else if let s = set.holdButtons.firstIndex(of: D) { r.down(s); r.stay(0.4); r.up(s) }
            else { XCTFail("\(b): no way to end drawing") }
            XCTAssertEqual(r.drawings, [true, false], "button \(b)"); r.assertQuiet("button \(b)")
        }
    }
    func testI35_theOtherButtonsWhileDrawing() {
        for b in WheelSetup.buttons where b < 100 {
            let r = Rig.wheelRig(setup { $0.button = b })
            r.stroke(to: 3000, 2500); XCTAssertEqual(r.strokes.count, 1); r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes.count, 0)
            r.pen = 2; r.report(); XCTAssertNil(r.wheel, "\(b): the upper pen button is redo"); XCTAssertEqual(r.strokes.count, 1, "\(b)"); r.pen = 0; r.report(); r.stay(0.05)
            r.clear(); r.actions = []; r.press(b); XCTAssertEqual(r.actions.map(\.1), [Settings.inkSet.tabletButtons[b]], "the short press of \(b) stays"); XCTAssertNil(r.wheel)
        }
        let r = Rig.wheelRig(setup { $0.button = 101 }); r.pen = 2; r.report(); r.stay(0.05); XCTAssertNil(r.wheel, "upper has the action of the lower one"); r.pen = 0; r.report(); r.stay(0.05); r.pen = 1; r.report(); XCTAssertNotNil(r.wheel)
    }

    // MARK: 31

    func testI31_theEngineUsesTheSetup() {
        let w = setup { $0.groups = [Grp(.shape, [.ink(.box), .ink(.line)]), Grp(.color, [.ink(.black)])]; $0.size = 1.4 }
        let r = Rig.wheelRig(w); r.openWheel(); XCTAssertEqual(r.wheel?.setup, w)
        r.go(0, 24 * 1.4 - 1); XCTAssertNil(r.wheel?.group, "inside the dead zone"); r.go(0, 24 * 1.4 + 1); XCTAssertEqual(r.wheel?.group, 0); r.go(0, 76 * 1.4 - 1); XCTAssertEqual(r.wheel?.isOpen, false); r.go(0, 76 * 1.4 + 1); XCTAssertEqual(r.wheel?.isOpen, true)
        r.go(14, 130); XCTAssertEqual(r.wheel?.item, 0); r.go(44, 130); XCTAssertEqual(r.wheel?.item, 1); r.go(46.5, 130); XCTAssertNil(r.wheel?.item); r.go(344, 130); XCTAssertNil(r.wheel?.item)
        r.go(0, 5); r.go(180, 130); XCTAssertEqual(r.wheel?.group, 1); XCTAssertEqual(r.wheel?.action, .ink(.black)); r.releaseWheel(); XCTAssertEqual(r.ink.color, .black)
    }
    func testI31_centerAtTheEdge() {
        for s in [0.7, 1.5] {
            let r = Rig.wheelRig(setup { $0.size = s }, at: CGPoint(x: 8, y: 1010)); r.openWheel(); assertNear(r.wheel?.center, CGPoint(x: 150 * s, y: side - 150 * s), 0.01, "size \(s)")
        }
        // Farther than `inner` from the center: nothing until the pen came inside.
        let r = Rig.wheelRig(setup { $0.size = 0.7 }, at: CGPoint(x: 105 - 54, y: 512)); r.openWheel(); r.stay(0.4); XCTAssertNil(r.wheel?.group, "54 points out, inner is 53.2")
        r.go(270, 52); XCTAssertEqual(r.wheel?.group, 4)
    }
    func testI31_anOpenWheelKeepsItsSetup() {
        let old = setup { $0.groups = [Grp(.color, [.ink(.green)]), Grp(.tool, [.ink(.marker)])] }
        let new = setup { $0.groups = [Grp(.shape, [.ink(.box)])]; $0.size = 1.5; $0.showTime = 0.5; $0.dwellTime = 1; $0.switchTime = 0.5 }
        let r = Rig.wheelRig(old); r.openWheel(); r.set { $0.wheel = new }; r.stay(0.15); XCTAssertEqual(r.wheel?.setup, old); XCTAssertEqual(r.wheel?.isVisible, true, "old showTime")
        r.go(180, 80); XCTAssertEqual(r.wheel?.isOpen, true, "old size"); XCTAssertEqual(r.wheel?.action, .ink(.marker)); r.releaseWheel(); XCTAssertEqual(r.ink.tool, .marker); XCTAssertEqual(r.ink.shape, nil)
        r.goTo(CGPoint(x: 512, y: 512)); r.stay(0.05); r.openWheel(); XCTAssertEqual(r.wheel?.setup, new); r.go(0, 130); XCTAssertEqual(r.wheel?.action, .ink(.box)); r.releaseWheel(); XCTAssertEqual(r.ink.shape, .box)
    }
    func testI31_theButtonChangesWhileTheWheelIsOpen() {
        for (old, new) in [(102, 101), (101, 102), (102, WheelSetup.buttons.first { $0 < 100 }!)] {
            let r = Rig.wheelRig(setup { $0.button = old }); r.pen = old - 100; r.report(); XCTAssertNotNil(r.wheel); r.set { $0.wheel.button = new }; r.report(); XCTAssertEqual(r.wheel?.setup.button, old, "\(old) to \(new)")
            r.go(0, 100); XCTAssertEqual(r.wheel?.group, 0); let a = r.wheel?.action; r.releaseWheel(); XCTAssertNil(r.wheel, "\(old) to \(new)"); XCTAssertEqual(a, r.wheels.dropLast().last??.action)
            r.stroke(to: 2400, 2400); XCTAssertEqual(r.strokes.count, 1, "\(old) to \(new): nothing is stuck"); XCTAssertTrue(r.engine.drawing); r.assertQuiet()
        }
    }
    func testI31_showTimeAndDwellTime() {
        for show in [0, 0.2, 0.5] {
            let r = Rig.wheelRig(setup { $0.showTime = show }); r.openWheel()
            if show > 0 { r.stay(show - 0.012); XCTAssertEqual(r.wheel?.isVisible, false, "\(show)") }
            r.stay(0.03); XCTAssertEqual(r.wheel?.isVisible, true, "\(show)")
        }
        for dwell in [0.1, 0.6, 1] {
            let r = Rig.wheelRig(setup { $0.dwellTime = dwell }); r.openWheel(); r.go(0, 50); r.stay(dwell - 0.012); XCTAssertEqual(r.wheel?.group, 0); XCTAssertEqual(r.wheel?.isOpen, false, "\(dwell)"); r.stay(0.02); XCTAssertEqual(r.wheel?.isOpen, true, "\(dwell)")
        }
    }
    func testI31_restingInAnotherPartChangesAfterSwitchTime() {
        for time in [0.1, 0.3, 0.5] { for s in [0.7, 1, 1.5] { for n in [2, 3, 5] {
            let w = setup { $0.switchTime = time; $0.size = s; $0.groups = Array(all.prefix(n)) }
            let r = Rig.wheelRig(w); r.openWheel(); r.go(0, 50 * s); r.stay(0.3); XCTAssertEqual(r.wheel?.isOpen, true)
            r.go(w.angle(group: 1), 50 * s); r.stay(time - 0.012); XCTAssertEqual(r.wheel?.group, 0, "switchTime \(time), size \(s), \(n) groups: too early"); r.stay(0.024); XCTAssertEqual(r.wheel?.group, 1, "switchTime \(time), size \(s), \(n) groups"); XCTAssertEqual(r.wheel?.isOpen, true)
        } } }
    }
    func testI31_noChangeAtInnerOrFarther() {
        for s in [0.7, 1.5] {
            let r = Rig.wheelRig(setup { $0.size = s }); r.openWheel(); r.go(0, 50 * s); r.stay(0.3); r.go(144, 76 * s + 1); r.stay(0.6); XCTAssertEqual(r.wheel?.group, 0, "\(s)"); r.go(144, 76 * s - 1); r.stay(0.15); XCTAssertEqual(r.wheel?.group, 2, "\(s)")
        }
    }

    // MARK: 32, the important property

    private func randomSetup(_ g: inout Gen) -> WheelSetup {
        func pick<T>(_ list: [T]) -> [T] { var l = list; for i in l.indices { l.swapAt(i, i + g.int(l.count - i)) }; return Array(l.prefix(g.int(4) == 0 ? l.count : 1 + g.int(l.count))) }
        func value(_ r: ClosedRange<Double>) -> Double { switch g.int(3) { case 0: return r.lowerBound; case 1: return r.upperBound; default: return r.lowerBound + (r.upperBound - r.lowerBound) * Double(g.int(1001)) / 1000 } }
        var w = WheelSetup.standard
        w.groups = pick(all).map { Grp($0.kind, pick($0.items)) }
        w.size = value(WheelSetup.sizes); w.showTime = value(WheelSetup.showTimes); w.dwellTime = value(WheelSetup.dwellTimes); w.switchTime = value(WheelSetup.switchTimes)
        return w
    }
    func testI32_straightMoveToEachItemForRandomSetups() {
        var gen = Gen(seed: 77), moves = 0, wrong: [String] = []
        for n in 0..<120 {
            let w = randomSetup(&gen); XCTAssertTrue(w.isValid)
            let r = Rig.wheelRig(w); r.openWheel()
            for (g, group) in w.groups.enumerated() { for (i, a) in group.items.enumerated() {
                let speed = [50.0, 50, 50, 55, 70, 100, 250, 1000, 1e5][gen.int(9)], end = [90.0, 118, 118, 160][gen.int(4)] * w.size
                r.goTo(r.wheel!.center); XCTAssertNil(r.wheel?.group); r.go(w.angle(group: g), 50 * w.size); r.stay(w.dwellTime + 0.02)
                XCTAssertEqual(r.wheel?.group, g); XCTAssertEqual(r.wheel?.isOpen, true)
                let p = r.place(w.angle(group: g), 50 * w.size), q = r.place(w.angle(group: g, item: i), end), k = max(1, Int((hypot(q.x - p.x, q.y - p.y) / speed / 0.006).rounded(.down)))
                var left: Int?
                for j in 1...k { let f = Double(j) / Double(k); r.goTo(CGPoint(x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f)); if r.wheel?.group != g, left == nil { left = j } }
                moves += 1
                if left != nil || r.wheel?.action != a { wrong.append("setup \(n): \(w.groups.count) groups, size \(w.size), switch \(w.switchTime), \(a.title) (item \(i) of \(group.items.count)) to \(end) at \(speed): left at \(left.map { "\($0)/\(k)" } ?? "-"), got \(r.wheel?.action?.title ?? "none")") }
                r.clear(); r.wheels = Array(r.wheels.suffix(1)); r.sheets = []
            } }
        }
        print("random setups: straight moves \(moves), wrong \(wrong.count)")
        XCTAssertEqual(wrong.count, 0, wrong.prefix(8).joined(separator: "\n"))
    }
    /// The same, for the worst shape of a group: six colors, at both size limits, each speed from 50.
    func testI32_straightMoveAtTheLimits() {
        var moves = 0, wrong: [String] = []
        for s in [0.7, 1, 1.5] { for t in [0.1, 0.5] { for n in [2, 3, 4, 5] {
            let w = setup { $0.size = s; $0.switchTime = t; $0.dwellTime = 0.1; $0.groups = Array(all.prefix(n)) }
            let r = Rig.wheelRig(w); r.openWheel()
            for (i, a) in w.groups[0].items.enumerated() { for speed in [50.0, 52, 60, 75, 100, 160] {
                r.goTo(r.wheel!.center); r.go(0, 50 * s); r.stay(0.12)
                let p = r.place(0, 50 * s), q = r.place(w.angle(group: 0, item: i), 118 * s), k = max(1, Int((hypot(q.x - p.x, q.y - p.y) / speed / 0.006).rounded(.down)))
                for j in 1...k { let f = Double(j) / Double(k); r.goTo(CGPoint(x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f)) }
                moves += 1; if r.wheel?.group != 0 || r.wheel?.action != a { wrong.append("size \(s), switch \(t), \(n) groups, \(a.title) at \(speed): \(r.wheel?.action?.title ?? "none")") }
                r.clear(); r.wheels = Array(r.wheels.suffix(1))
            } }
        } } }
        print("limit straight moves \(moves), wrong \(wrong.count)")
        XCTAssertEqual(wrong.count, 0, wrong.prefix(8).joined(separator: "\n"))
    }
}
