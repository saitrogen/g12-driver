import XCTest
import G12Core

typealias P = CGPoint
typealias Btn = Practice.Button
let area = CGRect(x: 0, y: 0, width: 4096, height: 4096)      // one tablet step is one screen point
let D = Action.drawOnScreen

/// Bit of each tablet button slot, from protocol.md.
let slotBits = [9, 10, 7, 8, 6, 11, 5, 0, 4, 1, 3, 2]

func bytes(x: Int, y: Int, raw: Int, slots: Set<Int>, pen: Int) -> [UInt8] {
    var keys = 0
    for s in slots { keys |= 1 << slotBits[s] }
    var b = [UInt8](repeating: 0, count: 64)
    b[0] = 6; b[1] = UInt8(x >> 8 & 255); b[2] = UInt8(x & 255); b[3] = UInt8(y >> 8 & 255); b[4] = UInt8(y & 255)
    b[5] = UInt8(raw >> 8 & 255); b[6] = UInt8(raw & 255); b[7] = 0x06; b[8] = 0xCD
    b[9] = [2, 4, 6][pen]; b[10] = 0x05
    b[11] = UInt8(0xFF & ~(keys & 0xFF)); b[12] = UInt8(0x33 & ~((keys >> 8) & 0x03) & ~((keys >> 6) & 0x30))
    b[13] = b[3]; b[14] = b[4]; b[16] = 0xFF; b[17] = 0xFF
    return b
}

/// A button of the drawing set that has this action.
func ink(_ a: Action, file: StaticString = #filePath, line: UInt = #line) -> Btn {
    if let i = Settings.inkSet.tabletButtons.firstIndex(of: a) { return Btn(i, holds: false) }
    if let i = Settings.inkSet.holdButtons.firstIndex(of: a) { return Btn(i, holds: true) }
    XCTFail("inkSet has no \(a)", file: file, line: line); return Btn(0, holds: false)
}

/// A real engine whose callbacks and sink calls feed a `Practice`.
final class Hand: EventSink {
    var practice: Practice
    var engine: Engine!
    var t = 10.0, x = 2000, y = 2000, raw = 1560, pen = 0
    var slots: Set<Int> = []
    var wheel: Wheel?, guide = Guide(), drawing = false
    private var nextTick = 10.0

    init(_ goals: [Practice.Goal], origin: P = .zero, tablet: [Int: Action] = [0: D], hold: [Int: Action] = [:]) {
        practice = Practice(goals)
        practice.origin = origin
        var s = Settings()
        s.profiles = []
        s.tabletButtons = (0..<12).map { tablet[$0] ?? .none }
        s.holdButtons = (0..<12).map { hold[$0] ?? .none }
        s.penButtons = [.none, .none]
        s.smoothing = 0; s.tapSteadiness = 0; s.keepProportions = false
        engine = Engine(settings: s, mapping: Mapping(settings: s, screen: area), sink: self)
        engine.onPressed = { [unowned self] in saw(.pressed($0)) }
        engine.onGuide = { [unowned self] in guide = $0; saw(.guide($0)) }
        engine.onDrawing = { [unowned self] in drawing = $0; saw(.drawing($0)) }
        engine.onInk = { [unowned self] sheet, _ in saw(.ink(sheet)) }
        engine.onWheel = { [unowned self] in wheel = $0; saw(.wheel($0)) }
    }
    func saw(_ e: Practice.Event) { practice.saw(e, at: t) }
    var done: Int { practice.done }
    var hint: Practice.Hint? { practice.hint }

    func proximity(entering: Bool, at: CGPoint) {}
    func move(to: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) { saw(.pen(held == .left ? .move : .hover, to, pressure: pressure)) }
    func button(_ b: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int) { if b == .left { saw(.pen(down ? .down : .up, at, pressure: pressure)) } }
    func key(code: UInt16, flags: UInt64, down: Bool) {}
    func scroll(lines: Int) {}
    func pan(dx: Double, dy: Double) {}
    func nextScreen() {}

    private func advance(_ d: Double) {
        let end = t + d
        while nextTick <= end { if nextTick >= t, engine.needsTick { t = nextTick; engine.tick(at: t) }; nextTick += 0.025 }
        t = end
    }
    private func send() { engine.handle(Report(bytes(x: x, y: y, raw: raw, slots: slots, pen: pen))!, at: t) }
    func report(_ nx: Int? = nil, _ ny: Int? = nil, raw r: Int? = nil) {
        advance(0.006); if let nx { x = nx }; if let ny { y = ny }; if let r { raw = r }; send()
    }
    func stay(_ s: Double) { let end = t + s; while t + 0.006 <= end + 1e-9 { report() } }
    func quiet(_ s: Double) { advance(s) }
    func glide(to nx: Int, _ ny: Int, steps: Int = 20) {
        let (sx, sy) = (x, y)
        for i in 1...steps { report(sx + (nx - sx) * i / steps, sy + (ny - sy) * i / steps) }
    }
    func touch(_ r: Int = 1200) { report(raw: r) }
    func lift() { report(raw: 1560) }
    /// Moves there in the air, then draws a straight stroke.
    func stroke(_ a: (Int, Int), _ b: (Int, Int)) { glide(to: a.0, a.1); stay(0.05); touch(); glide(to: b.0, b.1, steps: 30); lift(); stay(0.05) }
    func down(_ s: Int) { advance(0.03); slots.insert(s); send() }
    func up(_ s: Int) { advance(0.03); slots.remove(s); send() }
    func press(_ s: Int) { down(s); up(s); stay(0.03) }
    /// A short press, or a hold that is long enough.
    func act(_ b: Btn) { down(b.slot); if b.holds { stay(0.4) }; up(b.slot); stay(0.05) }
    func penButton(_ n: Int) { quiet(0.03); pen = n; report() }
    func startDrawing() { report(); act(Btn(0, holds: false)); XCTAssertTrue(drawing) }
    /// The pen to a place of the open wheel.
    func go(_ angle: Double, _ d: Double) {
        guard let c = wheel?.center else { return XCTFail("no wheel") }
        let a = angle * .pi / 180
        report(Int((c.x + d * sin(a)).rounded()), Int((c.y - d * cos(a)).rounded()))
    }
    /// Where an item of the standard wheel is.
    func item(_ a: InkCommand) -> (g: Int, i: Int) {
        for (g, group) in Wheel.groups.enumerated() { if let i = group.items.firstIndex(of: .ink(a)) { return (g, i) } }
        XCTFail("no item \(a)"); return (0, 0)
    }
    /// From the center of the open wheel to the item.
    func mark(_ c: InkCommand) { let (g, i) = item(c); go(Wheel.angle(group: g), 50); stay(0.3); go(Wheel.angle(group: g, item: i), 110); XCTAssertEqual(wheel?.action, .ink(c)) }
}
