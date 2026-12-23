import XCTest
@testable import G12Core

final class Recorder: EventSink {
    var log: [String] = [], moves: [CGPoint] = [], pressures: [Double] = []
    func proximity(entering: Bool, at: CGPoint) { log.append(entering ? "enter" : "leave") }
    func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) { moves.append(p); if held == .left { pressures.append(pressure) } }
    func button(_ b: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int) { log.append("\(b) \(down ? "down" : "up") \(clicks)") }
    func key(code: UInt16, flags: UInt64, down: Bool) { log.append("key \(code) \(down ? "down" : "up")") }
    func scroll(lines: Int) { log.append("scroll \(lines)") }
    var panned = CGPoint.zero
    func pan(dx: Double, dy: Double) { panned.x += dx; panned.y += dy }
    func nextScreen() { log.append("next screen") }
}

final class EngineTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func reports(_ name: String) throws -> [(Double, Report)] {
        let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "log")!
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { line in
            let p = line.split(separator: " ")
            return (Double(p[0])!, Report(p.dropFirst(2).map { UInt8($0, radix: 16)! })!)
        }
    }

    func replay(_ name: String, _ change: (inout Settings) -> Void = { _ in }) throws -> Recorder {
        var s = Settings(); change(&s)
        let sink = Recorder(), e = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink)
        var end = 0.0
        for (t, r) in try reports(name) { e.tick(at: t); e.handle(r, at: t); end = t }
        e.tick(at: end + 1)
        return sink
    }

    func report(x: Int = 2000, y: Int = 2000, raw: Int = 1576, pen: UInt8 = 2) -> Report {
        Report([6, UInt8(x >> 8), UInt8(x & 255), UInt8(y >> 8), UInt8(y & 255), UInt8(raw >> 8), UInt8(raw & 255), 6, 0xcd, pen, 5, 0xff, 0x33])!
    }

    func testAllTwelveTabletButtonsInOrder() throws {
        let sink = try replay("keys") { s in s.tabletButtons = (0..<12).map { .key(code: UInt16($0), flags: 0, label: "") } }
        XCTAssertEqual(sink.log, (0..<12).flatMap { ["key \($0) down", "key \($0) up"] })
        XCTAssertTrue(sink.moves.isEmpty, "tablet buttons must not move the cursor")
    }

    func testTapsGiveOneClickEach() throws {
        let log = try replay("taps").log
        let downs = try reports("taps").map { $0.1.raw < 1450 }
        let touches = zip([false] + downs, downs).filter { !$0 && $1 }.count
        XCTAssertEqual(log.filter { $0.hasPrefix("left down") }.count, touches)
        XCTAssertEqual(log.filter { $0.hasPrefix("left up") }.count, touches)
        XCTAssertEqual(log.first, "enter"); XCTAssertEqual(log.last, "leave")
    }

    func testLowerPenButtonRightClicks() throws {
        // The recording also has real gaps of 0.2-0.4 s, where the pen left the range.
        let clicks = try replay("pen-button-1").log.filter { $0 != "enter" && $0 != "leave" }
        XCTAssertEqual(clicks, Array(repeating: ["right down 1", "right up 1"], count: 3).flatMap { $0 })
    }

    func testUpperPenButton() throws {
        let log = try replay("pen-button-2").log
        XCTAssertTrue(log.contains("key 6 down") && log.contains("key 6 up"))
    }

    func testPressureReachesFullRange() throws {
        let sink = try replay("pressure")
        XCTAssertLessThan(sink.pressures.min()!, 0.05); XCTAssertEqual(sink.pressures.max()!, 1)
    }

    func testEdgesReachWholeScreen() throws {
        let m = try replay("edges") { $0.keepProportions = false }.moves
        XCTAssertLessThan(m.map(\.x).min()!, 5); XCTAssertLessThan(m.map(\.y).min()!, 5)
        XCTAssertGreaterThan(m.map(\.x).max()!, 1505); XCTAssertGreaterThan(m.map(\.y).max()!, 977)
    }

    func testLightFlickerDoesNotBreakLine() {
        let sink = Recorder(), s = Settings(), e = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink)
        for (i, raw) in [1576, 1446, 1455, 1449, 1460, 1440, 1500].enumerated() { e.handle(report(x: 2000 + i * 20, raw: raw), at: Double(i) * 0.006) }
        XCTAssertEqual(sink.log, ["enter", "left down 1", "left up 1"])
    }

    func testPenLeavingReleasesButton() {
        let sink = Recorder(), s = Settings(), e = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink)
        e.handle(report(raw: 1200), at: 0); e.tick(at: 0.05); XCTAssertTrue(e.inRange)
        e.tick(at: 0.2)
        XCTAssertEqual(sink.log, ["enter", "left down 1", "left up 1", "leave"])
    }

    func testDoubleClick() {
        let sink = Recorder(), s = Settings(), e = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink)
        for (i, raw) in [1200, 1576, 1200, 1576].enumerated() { e.handle(report(raw: raw), at: Double(i) * 0.08) }
        XCTAssertEqual(sink.log.filter { $0.contains("down") }, ["left down 1", "left down 2"])
    }

    func testUnplugReleasesKeys() {
        let sink = Recorder(), s = Settings(), e = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink)
        e.handle(report(pen: 6), at: 0); e.reset()
        XCTAssertEqual(sink.log, ["enter", "key 6 down", "key 6 up", "leave"])
    }

    func testRotationAndSecondScreen() {
        var s = Settings(); s.keepProportions = false
        let second = CGRect(x: 1512, y: -100, width: 1000, height: 800)
        func corner(_ r: Int) -> CGPoint { s.rotation = r; return Mapping(settings: s, screen: second).point(x: 0, y: 0) }
        XCTAssertEqual(corner(0), CGPoint(x: 1512, y: -100)); XCTAssertEqual(corner(90), CGPoint(x: 2511, y: -100))
        XCTAssertEqual(corner(180), CGPoint(x: 2511, y: 699)); XCTAssertEqual(corner(270), CGPoint(x: 1512, y: 699))
    }

    // MARK: 1.1

    func engine(_ change: (inout Settings) -> Void) -> (Engine, Recorder) {
        var s = Settings(); change(&s)
        let sink = Recorder()
        return (Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: sink), sink)
    }

    /// A slow line with 10 Hz shake, like an unsteady hand. Returns the mean distance from the clean line.
    func shake(smoothing: Double) -> Double {
        var f = Smoother(), sum = 0.0
        f.start(at: .zero, time: 0)
        for i in 1...300 {
            let t = Double(i) * 0.006
            sum += abs(f.next(CGPoint(x: 60 * t, y: 2 * sin(2 * .pi * 10 * t)), at: t, amount: smoothing).y)
        }
        return sum / 300
    }

    func testSmoothingRemovesShake() {
        let off = shake(smoothing: 0), low = shake(smoothing: 0.15), high = shake(smoothing: 1)
        print("shake off \(off), low \(low), high \(high)")
        XCTAssertLessThan(low, off * 0.9); XCTAssertLessThan(high, off * 0.5)
    }

    func testSmoothedLineStaysNearPenOnRealRecordings() throws {
        for name in ["edges", "pressure", "taps"] {
            let raw = try replay(name) { $0.smoothing = 0 }, low = try replay(name), high = try replay(name) { $0.smoothing = 1 }
            XCTAssertEqual(raw.log, low.log); XCTAssertEqual(raw.moves.count, high.moves.count)
            func worst(_ r: Recorder) -> Double { zip(raw.moves, r.moves).map { hypot($0.x - $1.x, $0.y - $1.y) }.max()! }
            print("\(name): worst lag low \(worst(low)), high \(worst(high))")
            // Tap steadiness holds the first point, so the worst case adds that distance.
            XCTAssertLessThanOrEqual(worst(low), Smoother.maxLag * 0.15 + 0.001); XCTAssertLessThanOrEqual(worst(high), Smoother.maxLag + 0.001)
        }
    }

    func testLineEndsExactlyAtPen() {
        let (e, sink) = engine { $0.smoothing = 1 }
        for i in 0..<20 { e.handle(report(x: 2000 + i * 30, raw: 1200), at: Double(i) * 0.006) }
        e.handle(report(x: 2600, raw: 1576), at: 0.12)
        XCTAssertEqual(sink.log.last, "left up 1"); XCTAssertEqual(e.position, e.mapping.point(x: 2600, y: 2000))
    }

    func testHoldPenButtonToScroll() {
        let (e, sink) = engine { $0.penButtons[0] = .holdToScroll }
        for i in 0..<10 { e.handle(report(y: 2000 + i * 40, raw: i < 5 ? 1576 : 1200, pen: 4), at: Double(i) * 0.006) }
        let start = e.mapping.point(x: 2000, y: 2000), end = e.mapping.point(x: 2000, y: 2360)
        XCTAssertEqual(sink.panned.y, end.y - start.y, accuracy: 0.001)
        XCTAssertTrue(sink.moves.isEmpty, "the cursor stays while the page scrolls")
        // The button is released while the tip still touches: no dot on the page.
        e.handle(report(y: 2360, raw: 1200), at: 0.06)
        XCTAssertEqual(sink.log, ["enter"])
        e.handle(report(y: 2360), at: 0.07); e.handle(report(y: 2360, raw: 1200), at: 0.08)
        XCTAssertEqual(sink.log, ["enter", "left down 1"])
    }

    func testScrollEndsWhenPenLeaves() {
        let (e, sink) = engine { $0.penButtons[0] = .holdToScroll }
        e.handle(report(pen: 4), at: 0); e.tick(at: 1)
        XCTAssertNil(e.panSlot)
        e.handle(report(x: 3000), at: 2); e.handle(report(x: 3000, raw: 1200), at: 2.01)
        XCTAssertEqual(sink.panned, .zero); XCTAssertEqual(sink.log.last, "left down 1")
    }

    func testNextScreenEndsTheLine() {
        let (e, sink) = engine { $0.penButtons[0] = .nextScreen }
        e.handle(report(raw: 1200), at: 0); e.handle(report(raw: 1200, pen: 4), at: 0.006); e.handle(report(raw: 1200, pen: 4), at: 0.012)
        XCTAssertEqual(sink.log, ["enter", "left down 1", "left up 1", "next screen"])
    }

    func testIdentifyShowsButtonsWithoutActions() throws {
        let (e, sink) = engine { $0.tabletButtons = Array(repeating: .scrollUp, count: 12) }
        e.identifying = true
        var seen: [Set<Int>] = []
        e.onPressed = { seen.append($0) }
        for (t, r) in try reports("keys") { e.handle(r, at: t) }
        XCTAssertEqual(seen, (0..<12).flatMap { [[$0], []] as [Set<Int>] })
        XCTAssertTrue(sink.log.isEmpty)
    }

    func testAppProfileChangesOnlyItsButtons() {
        var s = Settings(), p = Profile(id: "g", name: "Group", apps: ["x", "a.b"])
        p.tabletButtons[0] = .nextScreen; s.profiles = [p]
        XCTAssertEqual(s.resolved(for: "a.b").tabletButtons[0], .nextScreen)
        XCTAssertEqual(s.resolved(for: "a.b").tabletButtons[1], s.tabletButtons[1])
        XCTAssertEqual(s.resolved(for: "a.b").penButtons, s.penButtons)
        XCTAssertEqual(s.profile(for: "x")?.id, "g"); XCTAssertEqual(s.resolved(for: "g"), s); XCTAssertEqual(s.resolved(for: nil), s)
    }

    func testAppChangeDoesNotLeaveKeyStuck() {
        let (e, sink) = engine { _ in }
        e.handle(report(pen: 6), at: 0)
        e.settings.penButtons[1] = .none
        e.handle(report(), at: 0.006)
        XCTAssertEqual(sink.log, ["enter", "key 6 down", "key 6 up"])
    }

    func testSettingsFiles() throws {
        let old = #"{"areaScale":0.8,"firmness":300,"keepProportions":true,"penButtons":[{"middleClick":{}},{"none":{}}],"rotation":90,"tapSteadiness":2}"#
        let s = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
        XCTAssertEqual(s.areaScale, 0.8); XCTAssertEqual(s.penButtons, [.middleClick, .none]); XCTAssertEqual(s.smoothing, Settings().smoothing)
        var full = s; full.profiles = [Profile(id: "g", name: "Group", apps: ["a.b"])]; full.profiles[0].penButtons[1] = .holdToScroll; full.display = "all"
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(full)), full)
        for bad in [#"{"areaScale":0}"#, #"{"penButtons":[]}"#, #"{"rotation":45}"#, "[]"] {
            XCTAssertThrowsError(try JSONDecoder().decode(Settings.self, from: Data(bad.utf8)))
        }
    }

    // MARK: 1.2

    func testPresetsAreComplete() {
        for p in Preset.allCases {
            XCTAssertEqual(p.tabletButtons.count, 12); XCTAssertEqual(p.penButtons.count, 2)
            XCTAssertEqual(Set(p.tabletButtons).count, 12, "\(p.rawValue) has the same button twice")
            XCTAssertFalse(p.tabletButtons.contains(.none))
        }
        let apps = Preset.groups.flatMap(\.apps)
        XCTAssertEqual(Set(apps).count, apps.count, "an app can be in one group only")
        XCTAssertEqual(Settings().resolved(for: "org.oe-f.OpenBoard").tabletButtons, Preset.writing.tabletButtons)
        XCTAssertEqual(Settings().resolved(for: "com.apple.Notes").tabletButtons, Preset.general.tabletButtons)
    }

    func testUpdateFromOlderVersions() throws {
        func load(_ s: String) throws -> Settings { try JSONDecoder().decode(Settings.self, from: Data(s.utf8)) }
        let key = #"{"key":{"code":6,"flags":1048576,"label":"⌘Z"}}"#
        let old = String(decoding: try JSONEncoder().encode(Settings.oldButtons), as: UTF8.self)
        let untouched = try load(#"{"tabletButtons":\#(old)}"#)
        XCTAssertEqual(untouched.tabletButtons, Preset.general.tabletButtons); XCTAssertEqual(untouched.profiles, Preset.groups)
        XCTAssertEqual(try load(#"{"penButtons":[{"rightClick":{}},\#(key)]}"#).penButtons[1].title, "Undo")
        let changed = Array(repeating: key, count: 12).joined(separator: ",")
        XCTAssertEqual(try load(#"{"tabletButtons":[\#(changed)]}"#).tabletButtons.first?.title, "⌘Z", "own choices stay")
        XCTAssertEqual(try load(#"{"profiles":[]}"#).profiles, Preset.groups, "version 1.1 saved an empty list")
        XCTAssertEqual(try load(#"{"profiles":[],"showsNames":true}"#).profiles, [], "deleted groups stay deleted")
        let nulls = Array(repeating: "null", count: 12).joined(separator: ",")
        let one = try load(#"{"profiles":[{"id":"a.b","name":"App","penButtons":[null,\#(key)],"tabletButtons":[\#(nulls)]}]}"#)
        XCTAssertEqual(one.profile(for: "a.b")?.name, "App")
    }

    func testOpenBoardZoomInIsCorrectedInSavedSettings() throws {
        var s = Settings(); s.profiles[0].tabletButtons[11] = Preset.badZoomIn
        let fixed = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(fixed, Settings())
    }

    func testTitles() {
        XCTAssertEqual(Preset.writing.tabletButtons[1].title, "Redo"); XCTAssertEqual(Preset.writing.tabletButtons[1].shortcut, "⌘Y")
        XCTAssertEqual(Action.key(code: 6, flags: 0, label: "Z").title, "Z"); XCTAssertNil(Action.key(code: 6, flags: 0, label: "Z").shortcut)
        XCTAssertEqual(Action.key(code: 6, flags: 0, label: "Z", name: "").title, "Z")
    }
}
