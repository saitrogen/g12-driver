import XCTest
import G12Core

let screenA = CGRect(x: 100, y: 50, width: 1600, height: 1000)
/// Left of `screenA`, edges touching, so a line from one to the other stays inside the two.
let screenB = CGRect(x: -1820, y: 50, width: 1920, height: 1000)
let tip = 1200, hover = 1560

enum Ev: Equatable, CustomStringConvertible {
    case prox(Bool, CGPoint)
    case move(CGPoint, MouseButton?, Double, Int)
    case button(MouseButton, Bool, CGPoint, Double, Int)
    case key(UInt16, UInt64, Bool)
    case scroll(Int)
    case pan(Double, Double)
    case next

    var description: String {
        func p(_ q: CGPoint) -> String { String(format: "(%.2f,%.2f)", q.x, q.y) }
        switch self {
        case let .prox(e, q): return "\(e ? "ENTER" : "LEAVE")\(p(q))"
        case let .move(q, h, pr, c): return "move\(p(q)) held=\(h.map { "\($0)" } ?? "-") p=\(pr) c=\(c)"
        case let .button(b, d, q, pr, c): return "\(b) \(d ? "DOWN" : "UP")\(p(q)) p=\(pr) c=\(c)"
        case let .key(k, f, d): return "key \(k) f=\(f) \(d ? "DOWN" : "UP")"
        case let .scroll(l): return "scroll \(l)"
        case let .pan(x, y): return "pan \(x),\(y)"
        case .next: return "nextScreen"
        }
    }
    var point: CGPoint? {
        switch self {
        case let .prox(_, q), let .move(q, _, _, _), let .button(_, _, q, _, _): return q
        default: return nil
        }
    }
    var pressure: Double? {
        switch self {
        case let .move(_, _, p, _), let .button(_, _, _, p, _): return p
        default: return nil
        }
    }
    var isPan: Bool { if case .pan = self { return true }; return false }
    var isKey: Bool { if case .key = self { return true }; return false }
    var isScroll: Bool { if case .scroll = self { return true }; return false }
    var isProx: Bool { if case .prox = self { return true }; return false }
    /// Anything that an app would see as drawing or clicking.
    var isDraw: Bool {
        switch self {
        case .button: return true
        case let .move(_, h, _, _): return h != nil
        default: return false
        }
    }
}

final class Recorder: EventSink {
    var events: [Ev] = []
    var onNext: (() -> Void)?
    func proximity(entering: Bool, at: CGPoint) { events.append(.prox(entering, at)) }
    func move(to: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) { events.append(.move(to, held, pressure, clicks)) }
    func button(_ b: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int) { events.append(.button(b, down, at, pressure, clicks)) }
    func key(code: UInt16, flags: UInt64, down: Bool) { events.append(.key(code, flags, down)) }
    func scroll(lines: Int) { events.append(.scroll(lines)) }
    func pan(dx: Double, dy: Double) { events.append(.pan(dx, dy)) }
    func nextScreen() { events.append(.next); onNext?() }
}

func K(_ code: UInt16, _ flags: UInt64 = 0) -> Action { .key(code: code, flags: flags, label: "k\(code)") }

/// Bit of each tablet button slot, from protocol.md.
let slotBits = [9, 10, 7, 8, 6, 11, 5, 0, 4, 1, 3, 2]

/// Report bytes, built from protocol.md. `slots` are the tablet buttons that are down, `pen` 0 none, 1 lower, 2 upper.
func bytes(x: Int, y: Int, raw: Int, slots: Set<Int> = [], pen: Int = 0) -> [UInt8] {
    var keys = 0
    for s in slots { keys |= 1 << slotBits[s] }
    var b11 = 0xFF, b12 = 0x33
    b11 &= ~(keys & 0xFF)
    b12 &= ~((keys >> 8) & 0x03)
    b12 &= ~((keys >> 6) & 0x30)
    var b = [UInt8](repeating: 0, count: 64)
    b[0] = 6
    b[1] = UInt8(x >> 8 & 255); b[2] = UInt8(x & 255)
    b[3] = UInt8(y >> 8 & 255); b[4] = UInt8(y & 255)
    b[5] = UInt8(raw >> 8 & 255); b[6] = UInt8(raw & 255)
    b[7] = 0x06; b[8] = 0xCD
    b[9] = [2, 4, 6][pen]
    b[10] = 0x05
    b[11] = UInt8(b11); b[12] = UInt8(b12)
    b[13] = b[3]; b[14] = b[4]; b[16] = 0xFF; b[17] = 0xFF
    return b
}

/// A tablet with a clock: pen reports each 6 ms, `tick` each 25 ms.
final class Rig {
    let rec = Recorder()
    let engine: Engine
    var settings: Settings
    var t = 10.0
    var x = 2000, y = 2000, raw = hover, pen = 0
    var slots: Set<Int> = []
    var pressed: [Set<Int>] = []
    var actions: [(Int, Action)] = []
    var guides: [Guide] = []
    var drawings: [Bool] = []
    /// The place in `events` where drawing was turned on or off.
    var marks: [(Int, Bool)] = []
    var sheets: [(InkSheet, Double)] = []
    var wheels: [Wheel?] = []
    var wheel: Wheel? { wheels.last ?? nil }
    var ink: InkSheet { sheets.last?.0 ?? InkSheet() }
    var strokes: [InkStroke] { ink.strokes }
    var autoTick = true
    /// Call `tick` only while the engine asks for it (rule 27).
    var gated = false
    /// Waits until 30 ms after the last change of the same button, so that it is not a bounce (rule 23).
    var settles = true
    private var changed: [Int: Double] = [:], sentPen = 0
    /// Set when a tick did something while `needsTick` was false (rule 27).
    var idleTick: String?
    private var nextTick = 10.0

    /// Buttons do nothing unless given; no smoothing or steadiness unless changed.
    init(screen: CGRect = screenA, tablet: [Int: Action] = [:], hold: [Int: Action] = [:],
         penButtons: [Action] = [.none, .none], change: (inout Settings) -> Void = { _ in }) {
        var s = Settings()
        s.profiles = []
        s.tabletButtons = (0..<12).map { tablet[$0] ?? .none }
        s.holdButtons = (0..<12).map { hold[$0] ?? .none }
        s.penButtons = penButtons
        s.smoothing = 0; s.tapSteadiness = 0
        s.keepProportions = false
        change(&s)
        settings = s
        engine = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: rec)
        engine.onPressed = { [unowned self] in pressed.append($0) }
        engine.onAction = { [unowned self] in actions.append(($0, $1)) }
        engine.onDrawing = { [unowned self] in drawings.append($0); marks.append((rec.events.count, $0)) }
        engine.onInk = { [unowned self] in sheets.append(($0, $1)) }
        engine.onWheel = { [unowned self] in wheels.append($0) }
        engine.onGuide = { [unowned self] in guides.append($0) }
    }
    private var callbacks: [Int] { [rec.events.count, pressed.count, actions.count, guides.count, drawings.count, sheets.count, wheels.count] }
    var events: [Ev] { rec.events }
    var draws: [Ev] { rec.events.filter(\.isDraw) }
    var guide: Guide { guides.last ?? Guide() }
    func clear() { rec.events = []; pressed = []; actions = [] }
    func press(_ s: Int) { down(s); quiet(0.01); up(s) }
    var here: CGPoint { engine.mapping.point(x: x, y: y) }

    private func settle(_ buttons: [Int]) {
        guard settles else { return }
        let ready = buttons.compactMap { changed[$0] }.max().map { $0 + 0.03 } ?? 0
        if ready > t { quiet(ready - t) }
    }
    private func ticks(to end: Double) {
        guard autoTick else { return }
while nextTick <= end {
            if nextTick >= t, !gated || engine.needsTick {
                let idle = !engine.needsTick, before = callbacks
                engine.tick(at: nextTick)
                if idle, callbacks != before { idleTick = idleTick ?? "tick at \(nextTick) did something while needsTick was false" }
            }
            nextTick += 0.025
        }
    }
    private func send() { engine.handle(Report(bytes(x: x, y: y, raw: raw, slots: slots, pen: pen))!, at: t) }

    /// One pen report, 6 ms after the last event.
    func report(_ nx: Int? = nil, _ ny: Int? = nil, raw r: Int? = nil) {
        if pen != sentPen { settle([100]) }
        ticks(to: t + 0.006); t += 0.006
        if pen != sentPen { changed[100] = t; sentPen = pen }
        if let nx { x = nx }; if let ny { y = ny }; if let r { raw = r }
        send()
    }
    /// Pen stays where it is, sending reports.
    func stay(_ seconds: Double) { let end = t + seconds; while t + 0.006 <= end + 1e-9 { report() } }
    func glide(to nx: Int, _ ny: Int, steps: Int = 20) {
        let (sx, sy) = (x, y)
        for i in 1...steps { report(sx + (nx - sx) * i / steps, sy + (ny - sy) * i / steps) }
    }
    func touch() { report(raw: tip) }
    func lift() { report(raw: hover) }
    /// Time without any report.
    func quiet(_ seconds: Double) { let end = t + seconds; ticks(to: end); t = end }
    func leave() { quiet(0.2) }
    /// Tablet button report: repeats the last pen data, sent only on a change.
    func down(_ s: Int...) {
        settle(s); ticks(to: t + 0.001); t += 0.001; for b in s { changed[b] = t }
        slots.formUnion(s); send()
    }
    func up(_ s: Int...) {
        settle(s); ticks(to: t + 0.001); t += 0.001; for b in s { changed[b] = t }
        slots.subtract(s); send()
    }
    func set(_ change: (inout Settings) -> Void) { change(&settings); engine.settings = settings }
    var dump: String { events.map(\.description).joined(separator: "\n") }
}

/// Checks invariants 1, 2 and 4 on an event list.
struct Checker {
    var held: [MouseButton: Int] = [:], keys: [UInt16: Int] = [:], near = false, index = 0
    var overlaps = 0
    mutating func feed(_ events: [Ev], screens: [CGRect]) -> String? {
        while index < events.count {
            let e = events[index]; index += 1
            if let q = e.point, !screens.contains(where: { q.x >= $0.minX && q.x <= $0.maxX && q.y >= $0.minY && q.y <= $0.maxY }) {
                return "R4 point outside the screen: \(e)"
            }
            if let p = e.pressure, !(p >= 0 && p <= 1) { return "R4 pressure: \(e)" }
            switch e {
            case let .prox(entering, _):
                if entering == near { return "R2 proximity does not alternate: \(e)" }
                near = entering
                if !entering, held.values.contains(where: { $0 > 0 }) { return "R2 mouse button down at leave: \(held)" }
            case let .button(b, true, _, _, _):
                if held[b, default: 0] > 0 { overlaps += 1 }
                held[b, default: 0] += 1
            case let .button(b, false, _, _, _):
                if held[b, default: 0] == 0 { return "R1 \(b) up without down" }
                held[b]! -= 1
            case let .key(k, _, true):
                if keys[k, default: 0] > 0 { overlaps += 1 }
                keys[k, default: 0] += 1
            case let .key(k, _, false):
                if keys[k, default: 0] == 0 { return "R1 key \(k) up without down" }
                keys[k]! -= 1
            default: break
            }
        }
        return nil
    }
    var stuck: String? {
        let m = held.filter { $0.value > 0 }, k = keys.filter { $0.value > 0 }
        return m.isEmpty && k.isEmpty ? nil : "R1 still down: \(m) \(k)"
    }
}

extension Rig {
    func check(_ screens: [CGRect] = [screenA], finished: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        var c = Checker()
        // The list can start after a `clear()` with the pen in range.
        if case .prox(false, _)? = events.first(where: \.isProx) { c.near = true }
        if let e = c.feed(events, screens: screens) { return XCTFail("\(e)\n\(dump)", file: file, line: line) }
        if finished, let e = c.stuck { XCTFail("\(e)\n\(dump)", file: file, line: line) }
    }
}

func assertNear(_ a: CGPoint?, _ b: CGPoint?, _ tol: Double = 0.01, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    guard let a, let b else { return XCTFail("missing point \(String(describing: a)) \(String(describing: b)) \(msg)", file: file, line: line) }
    if hypot(a.x - b.x, a.y - b.y) > tol { XCTFail("\(a) is not \(b) (within \(tol)) \(msg)", file: file, line: line) }
}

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
