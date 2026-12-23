import XCTest
import G12Core

/// SplitMix64: the same seed gives the same sequence.
struct Gen {
    var s: UInt64
    init(seed: UInt64) { s = seed }
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15; var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31)
    }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

enum Op {
    case pen(Int, Int, Int), button(Int), penButton(Int), wait(Double), stay(Double), reset, settings(UInt64), screen(Bool), identifying(Bool)
}

final class RandomTests: XCTestCase {
    static func settings(_ seed: UInt64) -> Settings {
        var g = Gen(seed: seed), s = Settings()
        let pool = everyAction + [K(40), K(41), K(42, 0x20000), .straightLine, .fineArea, .holdToScroll]
        s.profiles = []
        s.tabletButtons = (0..<12).map { _ in pool[g.int(pool.count)] }
        s.holdButtons = (0..<12).map { _ in g.int(2) == 0 ? .none : pool[g.int(pool.count)] }
        s.penButtons = [pool[g.int(pool.count)], pool[g.int(pool.count)]]
        s.rotation = g.int(4) * 90; s.areaScale = [0.5, 0.75, 1][g.int(3)]; s.keepProportions = g.int(2) == 0
        s.smoothing = [0, 0.15, 1][g.int(3)]; s.tapSteadiness = [0, 2, 5][g.int(3)]
        return s
    }
    static func ops(_ seed: UInt64, upBeforeReset: Bool) -> [Op] {
        var g = Gen(seed: seed), out: [Op] = [.settings(g.next()), .pen(2000, 2000, hover)]
        var x = 2000, y = 2000, touching = false, down: Set<Int> = []
        for _ in 0..<(10 + g.int(70)) {
            switch g.int(20) {
            case 0..<8:
                if g.int(4) == 0 { touching.toggle() }
                for _ in 0..<(1 + g.int(6)) {
                    x = min(4096, max(0, x + g.int(400) - 200)); y = min(4096, max(0, y + g.int(400) - 200))
                    out.append(.pen(x, y, touching ? 800 + g.int(660) : 1475 + g.int(120)))
                }
            case 8..<13: let b = g.int(4); down.formSymmetricDifference([b]); out.append(.button(b))
            case 13: out.append(.penButton(g.int(3)))
            case 14: out.append(.wait([0.05, 0.09, 0.11, 0.35][g.int(4)]))
            case 15: out.append(.stay([0.05, 0.28, 0.35][g.int(3)]))
            case 16:
                if upBeforeReset { out += down.sorted().map { .button($0) }; down = [] }
                out.append(.reset)
            case 17: out.append(.settings(g.next()))
            case 18: out.append(.screen(g.int(2) == 0))
            default: out.append(.identifying(g.int(3) == 0))
            }
        }
        return out
    }
    /// Runs the steps. Returns the first broken invariant.
    static func run(_ ops: [Op], syncScreen: Bool, endWithReset: Bool, buttonsCount: Bool = false, log: ((String) -> Void)? = nil) -> String? {
        let r = Rig(); r.settles = false; var c = Checker(), lastPen = -1.0, screen = screenA
        func remap() { r.engine.mapping = Mapping(settings: r.settings, screen: screen) }
        if syncScreen { r.rec.onNext = { screen = screen == screenA ? screenB : screenA; remap() } }
        func check() -> String? {
            if let e = c.feed(r.events, screens: [screenA, screenB]) { return e }
            if r.engine.inRange != c.near { return "R2 inRange \(r.engine.inRange) but proximity says \(c.near)" }
            if lastPen >= 0, r.t - lastPen > 0.13, r.engine.inRange { return "R3 pen still in range" }
            if let a = r.guide.area, ![screenA, screenB].contains(where: { $0.insetBy(dx: -0.01, dy: -0.01).contains(a) }) { return "R4 guide outside: \(a)" }
            return nil
        }
        for op in ops {
            let n = r.events.count
            switch op {
            case let .pen(x, y, raw): r.report(x, y, raw: raw); lastPen = r.t
            case let .button(s): if r.slots.contains(s) { r.up(s) } else { r.down(s) }
                if buttonsCount, r.engine.inRange { lastPen = r.t }
            case let .penButton(p): r.pen = p; r.report(); lastPen = r.t
            case let .wait(s): r.quiet(s)
            case let .stay(s): r.stay(s); lastPen = r.t
            case .reset:
                r.engine.reset()
                if let e = check() ?? c.stuck { return "\(e) (after reset)" }
                if r.guide != Guide() { return "R3 guide after reset" }
                if r.engine.inRange { return "R3 in range after reset" }
            case let .settings(s): r.settings = settings(s); r.engine.settings = r.settings; remap()
            case let .screen(b): screen = b ? screenB : screenA; remap()
            case let .identifying(b): r.engine.identifying = b
            }
            log?("\(op)"); for e in r.events[n...] { log?("      \(e)") }
            if let e = check() { return e }
        }
        if endWithReset {
            r.engine.reset()
        } else {
            r.raw = hover; r.pen = 0; r.report(); for s in r.slots.sorted() { r.up(s) }; r.quiet(0.4)
        }
        if let e = check() ?? c.stuck { return "\(e) (at the end)" }
        if r.guide != Guide() { return "R3 guide left at the end" }
        if r.engine.inRange { return "R3 in range at the end" }
        let n = r.events.count
        r.quiet(0.5)
        if let e = r.idleTick { return "R27 \(e)" }
        return r.events.count == n ? nil : "R3 something was still waiting: \(r.events[n...])"
    }
    static func shrink(_ ops: [Op], _ fails: ([Op]) -> Bool) -> [Op] {
        var ops = ops, size = max(1, ops.count / 2)
        while true {
            var i = 0, removed = false
            while i < ops.count {
                var t = ops; t.removeSubrange(i..<min(ops.count, i + size))
                if fails(t) { ops = t; removed = true } else { i += size }
            }
            if size == 1, !removed { return ops }
            if !removed || size > 1 { size = max(1, size / 2) }
        }
    }
    func testR1to4_random() { search(upBeforeReset: false) }
    /// Avoids the causes of testR8_buttonComesUpAfterReset and testR3_quickButtonReportsAreNotPenData, so that they do
    /// not hide other failures: buttons come up before a reset, and a button report may count as pen data for the time limit.
    func testR1to4_randomWithoutKnownCauses() { search(upBeforeReset: true) }
    private func search(upBeforeReset: Bool) {
        var found: [String: Int] = [:]
        for seed in 1...6000 as ClosedRange<UInt64> {
            let ops = Self.ops(seed, upBeforeReset: upBeforeReset), sync = seed % 2 == 0, end = seed % 3 == 0
            guard let e = Self.run(ops, syncScreen: sync, endWithReset: end, buttonsCount: upBeforeReset) else { continue }
            let kind = String(e.prefix(14))
            found[kind, default: 0] += 1
            if found[kind]! > 1 { continue }
            let small = Self.shrink(ops) { Self.run($0, syncScreen: sync, endWithReset: end, buttonsCount: upBeforeReset)?.hasPrefix(kind) == true }
            var log = ""
            let why = Self.run(small, syncScreen: sync, endWithReset: end, buttonsCount: upBeforeReset) { log += $0 + "\n" }
            let st = small.compactMap { if case let .settings(s) = $0 { Self.settings(s) } else { nil } }
            let used = st.map { s in "tablet 0-3 \(s.tabletButtons.prefix(4).map(\.title)) hold \(s.holdButtons.prefix(4).map(\.title)) pen \(s.penButtons.map(\.title))" }
            XCTFail("seed \(seed): \(why ?? e)\nshort sequence (sync screen \(sync), end with reset \(end)):\n\(log)settings: \(used)")
        }
        print("random failures by kind:", found)
    }
}
