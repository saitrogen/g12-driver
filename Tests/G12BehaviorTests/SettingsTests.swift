import XCTest
import G12Core

func recording(_ name: String) throws -> [(Double, [UInt8])] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("G12CoreTests/Fixtures/\(name).log")
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
        let f = $0.split(separator: " "); return (Double(f[0])!, f[2...].map { UInt8($0, radix: 16)! })
    }
}
func json(_ s: Settings) throws -> [String: Any] { try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any] }
func decoded(_ d: [String: Any]) throws -> Settings { try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: d)) }
/// The valid range is not in the specification, so ask the decoder.
let validFirmness: [Double] = [50, 100, 150, 200, 300, 384, 500, 600, 800, 1000].filter {
    var d = try! json(Settings()); d["firmness"] = $0; return (try? decoded(d)) != nil
}

final class SettingsTests: XCTestCase {
    func testR0_reportLength() {
        let b = bytes(x: 0x123, y: 0xFFF, raw: 1500, slots: [0], pen: 1)
        XCTAssertNil(Report(Array(b.prefix(12)))); XCTAssertNil(Report([]))
        let r = Report(Array(b.prefix(13)))
        XCTAssertEqual(r?.x, 0x123); XCTAssertEqual(r?.y, 0xFFF); XCTAssertEqual(r?.raw, 1500); XCTAssertEqual(r?.keys, 1 << 9)
        XCTAssertEqual(Report.keyOrder, slotBits)
    }
    func testR21_roundTrip() throws {
        var g = Gen(seed: 7)
        for _ in 0..<300 {
            var s = Settings()
            func act() -> Action { g.int(5) == 0 ? .key(code: .max, flags: g.next(), label: "é\"\n", name: g.int(2) == 0 ? nil : "") : everyAction[g.int(everyAction.count)] }
            s.tabletButtons = (0..<12).map { _ in act() }; s.holdButtons = (0..<12).map { _ in act() }; s.penButtons = [act(), act()]
            s.profiles = (0..<g.int(4)).map { i in
                var p = Profile(id: "p\(i)", name: "N \(i)", apps: (0..<g.int(3)).map { "app\(i).\($0)" })
                p.tabletButtons = (0..<12).map { _ in g.int(2) == 0 ? nil : act() }; p.holdButtons = (0..<12).map { _ in g.int(2) == 0 ? nil : act() }
                p.penButtons = [nil, act()]; return p
            }
            s.rotation = [0, 90, 180, 270][g.int(4)]; s.areaScale = 0.5 + Double(g.int(51)) / 100; s.keepProportions = g.int(2) == 0
            s.showsNames = g.int(2) == 0; s.display = g.int(2) == 0 ? nil : "Display 1"
            s.firmness = validFirmness[g.int(validFirmness.count)]; s.tapSteadiness = Double(g.int(7)); s.smoothing = Double(g.int(101)) / 100
            XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)), s)
        }
        XCTAssertEqual(try decoded(json(Settings())), Settings())
    }
    func testR21_missingValues() throws {
        XCTAssertEqual(try decoded([:]), Settings())
        var changed = Settings(); changed.rotation = 90; changed.smoothing = 0.7; changed.showsNames.toggle(); changed.areaScale = 0.6
        for key in try json(changed).keys {
            var d = try json(changed); d[key] = nil
            guard let s = try? decoded(d) else { XCTFail("a file without \(key) does not load"); continue }
            var want = try json(changed); want[key] = try json(Settings())[key]
            XCTAssertEqual(s, try decoded(want), key)
        }
    }
    func testR21_missingValuesInAGroup() throws {
        for key in ["penButtons", "tabletButtons", "holdButtons"] {
            var d = try json(Settings()), p = try XCTUnwrap(d["profiles"] as? [[String: Any]])
            p[0][key] = nil; d["profiles"] = p
            XCTAssertNoThrow(try decoded(d), key)
        }
    }
    func testR21_badValuesThrow() throws {
        let bad: [(String, [Any])] = [("rotation", [45, -90, 360, "x"]), ("areaScale", [0, -1, 1.5, 100]), ("firmness", [0, -5, 1e9]),
                                      ("tapSteadiness", [-1, 1e6]), ("smoothing", [-0.1, 1.1, 50])]
        for (key, values) in bad { for v in values {
            var d = try json(Settings()); d[key] = v
            XCTAssertThrowsError(try decoded(d), "\(key) = \(v)")
        } }
        for key in ["penButtons", "tabletButtons", "holdButtons"] { for change in [-1, 1] {
            var d = try json(Settings()), a = d[key] as! [Any]
            if change < 0 { a.removeLast() } else { a.append(a[0]) }
            d[key] = a; XCTAssertThrowsError(try decoded(d), "\(key) \(a.count)")
            d = try json(Settings()); var p = d["profiles"] as! [[String: Any]]
            var b = p[0][key] as! [Any]; if change < 0 { b.removeLast() } else { b.append(b[0]) }
            p[0][key] = b; d["profiles"] = p; XCTAssertThrowsError(try decoded(d), "group \(key) \(b.count)")
        } }
    }

    func testR22_groupsAndNil() {
        var s = Settings()
        s.tabletButtons = (0..<12).map { K(UInt16(100 + $0)) }; s.holdButtons = (0..<12).map { K(UInt16(200 + $0)) }; s.penButtons = [K(1), K(2)]
        var p = Profile(id: "g", name: "G", apps: ["a.b", "c.d"])
        XCTAssertEqual(p.tabletButtons, Array(repeating: nil, count: 12)); XCTAssertEqual(p.holdButtons.count, 12); XCTAssertEqual(p.penButtons, [nil, nil])
        p.tabletButtons[0] = K(10)                               // own short press only
        p.tabletButtons[1] = K(11); p.holdButtons[1] = K(21)     // both
        p.holdButtons[2] = K(22)                                 // own hold only
        p.tabletButtons[3] = Action.none                         // own "nothing"
        p.penButtons[1] = K(12)
        s.profiles = [p]
        for app in ["a.b", "c.d"] {
            XCTAssertEqual(s.profile(for: app)?.id, "g")
            let r = s.resolved(for: app)
            XCTAssertEqual(Array(r.tabletButtons.prefix(5)), [K(10), K(11), K(102), .none, K(104)])
            XCTAssertEqual(Array(r.holdButtons.prefix(5)), [.none, K(21), K(22), .none, K(204)])
            XCTAssertEqual(r.penButtons, [K(1), K(12)])
        }
        for app in ["x", "a", "", nil] {
            XCTAssertNil(s.profile(for: app)); let r = s.resolved(for: app)
            XCTAssertEqual(r.tabletButtons, s.tabletButtons); XCTAssertEqual(r.holdButtons, s.holdButtons); XCTAssertEqual(r.penButtons, s.penButtons)
        }
    }
    func testR22_presets() {
        for p in Preset.allCases { XCTAssertEqual(p.tabletButtons.count, 12); XCTAssertEqual(p.holdButtons.count, 12); XCTAssertEqual(p.penButtons.count, 2) }
        for preset in Preset.allCases {
            var s = Settings(); s.holdButtons = Array(repeating: K(99), count: 12)
            var p = Profile(id: "g", name: "G", apps: ["a"]); p.apply(preset); s.profiles = [p]
            let r = s.resolved(for: "a")
            XCTAssertEqual(r.tabletButtons, preset.tabletButtons, "\(preset)"); XCTAssertEqual(r.holdButtons, preset.holdButtons, "\(preset)")
        }
        for g in Preset.groups { XCTAssertFalse(g.apps.isEmpty) }
    }
    func testR22_groupChangeWhileAButtonIsHeld() {
        for (from, to) in [("a", "b"), ("b", "a")] { for wait in [0.1, 0.4] {
            let r = Rig()
            var s = r.settings
            var a = Profile(id: "a", name: "A", apps: ["a"]), b = Profile(id: "b", name: "B", apps: ["b"])
            a.tabletButtons[0] = K(1); a.holdButtons[0] = .fineArea; b.tabletButtons[0] = K(2); b.holdButtons[0] = .straightLine
            s.profiles = [a, b]
            r.engine.settings = s.resolved(for: from); r.report(); r.down(0); r.stay(wait)
            r.engine.settings = s.resolved(for: to); r.stay(0.05); r.up(0); r.report(); r.check(); XCTAssertEqual(r.guide, Guide())
            r.clear(); r.down(0); r.up(0); XCTAssertEqual(r.events.filter(\.isKey), [.key(to == "a" ? 1 : 2, 0, true), .key(to == "a" ? 1 : 2, 0, false)])
        } }
    }
}
