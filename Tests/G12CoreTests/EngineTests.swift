import XCTest
@testable import G12Core

final class Recorder: EventSink {
    var log: [String] = [], moves: [CGPoint] = [], pressures: [Double] = []
    func proximity(entering: Bool, at: CGPoint) { log.append(entering ? "enter" : "leave") }
    func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) { moves.append(p); if held == .left { pressures.append(pressure) } }
    func button(_ b: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int) { log.append("\(b) \(down ? "down" : "up") \(clicks)") }
    func key(code: UInt16, flags: UInt64, down: Bool) { log.append("key \(code) \(down ? "down" : "up")") }
    func scroll(lines: Int) { log.append("scroll \(lines)") }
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
}
