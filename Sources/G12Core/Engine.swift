import CoreGraphics
import Foundation

public enum MouseButton: Int { case left = 0, right, middle }

/// Receives what the pen does. The app posts system events; tests record them.
public protocol EventSink: AnyObject {
    func proximity(entering: Bool, at: CGPoint)
    func move(to: CGPoint, held: MouseButton?, pressure: Double, clicks: Int)
    func button(_ b: MouseButton, down: Bool, at: CGPoint, pressure: Double, clicks: Int)
    func key(code: UInt16, flags: UInt64, down: Bool)
    func scroll(lines: Int)
    /// The page follows the pen: positive = right and down.
    func pan(dx: Double, dy: Double)
    func nextScreen()
}

/// Lines that the app shows on the screen to help the user. Nothing here reaches other apps.
public struct Guide: Equatable {
    /// The part of the screen that the tablet covers in fine writing.
    public var area: CGRect?
    /// The straight line that will be drawn when the pen lifts.
    public var from: CGPoint?, to: CGPoint?
    public init() {}
}

/// Turns reports into events. Use from one thread only.
public final class Engine {
    // The pen touches below 1450. It lifts only above 1470, so light writing does not break up.
    static let touch = 1450, lift = 1470
    static let doubleClickTime = 0.4, doubleClickDistance = 8.0
    /// The tablet sends nothing when the pen leaves, so silence means "gone".
    public static let silence = 0.1
    /// Tablet buttons repeat the last pen position. Only close reports or new values prove that the pen is there.
    static let streamGap = 0.03
    /// A tablet button that stays down this long does its hold action.
    static let holdTime = 0.3
    /// A worn switch can change several times in one press. After a change, a button keeps its state this long.
    static let bounceTime = 0.025
    /// Part of the screen that fine writing covers.
    static let fineScale = 0.35

    public var settings: Settings
    public var mapping: Mapping {
        didSet {
            guard mapping.screen != oldValue.screen else { return }
            if last == nil { position = Self.middle(mapping.screen) }
            closeWheel(); release(); drawLine(at: lastTime); blockTip() // a stroke must not jump to the new screen
            fineAnchor = nil; guide.area = nil // fine writing starts again there
        }
    }
    /// Buttons report through `onPressed` but do nothing, so the settings window can show which one is pressed.
    public var identifying = false
    /// Slots that are down: 0-11 = tablet buttons, 101 and 102 = pen buttons.
    public var onPressed: ((Set<Int>) -> Void)?
    /// A tablet button did this.
    public var onAction: ((Int, Action) -> Void)?
    public var onGuide: ((Guide) -> Void)?
    /// The pen draws on the clear sheet (docs/ink.md) and not in the app.
    public private(set) var drawing = false
    public var onDrawing: ((Bool) -> Void)?
    public var onInk: ((InkSheet, Double) -> Void)?
    /// The wheel that is open now. nil = closed.
    public var onWheel: ((Wheel?) -> Void)?
    private unowned let app: EventSink
    private let ink: InkRouter
    private var sink: EventSink { drawing ? ink : app }
    private var buttons: Settings.ButtonSet {
        drawing ? settings.inkButtons : .init(penButtons: settings.penButtons, tabletButtons: settings.tabletButtons, holdButtons: settings.holdButtons)
    }

    var last: Report?, lastTime = -1.0, lastSeen = -1.0
    public private(set) var inRange = false
    var held: MouseButton?, heldBy = 0 // 0 = tip, else pen button number
    /// `keys` are the tablet buttons without bounces, `rawKeys` the ones in the last report.
    var penButton = 0, penChanged = -1.0, keys: UInt16 = 0, rawKeys: UInt16 = 0, keyChanged = [Double](repeating: -1, count: 12)
    /// Button changes that were too short to be real.
    public private(set) var bounces = 0
    /// `tick` has work to do. If false, the app can stop its timer until the next report.
    public var needsTick: Bool { inRange || !waiting.isEmpty || keys != rawKeys || (drawing && ink.sheet.isFading) }
    /// `position` is the cursor. `penPoint` is the pen, without smoothing and tap steadiness.
    var position: CGPoint, penPoint = CGPoint.zero, downAt: CGPoint?
    var clicks = 0, lastDown = (time: -1.0, at: CGPoint.zero)
    var pressed: [Int: Action] = [:] { didSet { reportPressed() } }
    /// Buttons that are down, but not yet a short press or a hold.
    var waiting: [Int: (since: Double, tap: Action, hold: Action)] = [:] { didSet { reportPressed() } }
    var reported: Set<Int> = []
    var guide = Guide() { didSet { if guide != oldValue { onGuide?(guide) } } }
    var fineSlot: Int?, fineAnchor: CGPoint?
    var straightSlot: Int?, linePressures: [Double] = []
    var smoother = Smoother()
    var wheelSlot: Int?
    var wheel: Wheel? { didSet { if wheel != oldValue { onWheel?(wheel) } } }
    var panSlot: Int?, panFrom: CGPoint?
    /// The tip must lift before it can click again (after a scroll or a screen change).
    var tipBlocked = false
    /// The tip touches the tablet, whatever it does on the screen.
    var touching = false

    public init(settings: Settings, mapping: Mapping, sink: EventSink) {
        self.settings = settings; self.mapping = mapping; app = sink
        ink = InkRouter(app: sink)
        position = Self.middle(mapping.screen)
        ink.changed = { [unowned self] in onInk?(ink.sheet, ink.time) }
    }
    private static func middle(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    public func handle(_ r: Report, at t: Double) {
        advance(to: t) // time limits count from the report, not from the next tick
        let previous = last, gap = t - lastTime, keysChanged = r.keys != rawKeys
        last = r; lastTime = t
        handleKeys(r.keys, at: t)
        let changed = previous.map { $0.x != r.x || $0.y != r.y || $0.raw != r.raw || $0.penButton != r.penButton } ?? (r.keys == 0)
        guard changed || (gap < Self.streamGap && inRange && !keysChanged) else { wheel?.update(penPoint, at: t); return }
        lastSeen = t

        let isNewTouch = !touching && r.raw < Self.touch
        touching = r.raw < Self.touch || (touching && r.raw <= Self.lift)
        if isNewTouch && held == nil && !tipBlocked && panSlot == nil && guide.from == nil && wheel == nil {
            for (slot, w) in oldestFirst where w.hold == .straightLine || w.hold == .fineArea || (w.hold == .drawOnScreen && !drawing) { startHold(slot, at: t) }
            tipBlocked = false // this touch is new, so it may draw
        }
        let target = aim(mapping.point(x: r.x, y: r.y))
        penPoint = target
        if !inRange { inRange = true; position = target; sink.proximity(entering: true, at: target) }
        let pressure = min(max(Double(Self.touch - r.raw) / settings.firmness, 0), 1)

        if let start = downAt, hypot(target.x - start.x, target.y - start.y) > settings.tapSteadiness { downAt = nil }
        let tipWasDown = held != nil && heldBy == 0
        let tip = tipWasDown || tipBlocked || guide.from != nil ? r.raw <= Self.lift : r.raw < Self.touch
        // The first and last points of a line are exact. Only the points between them are smoothed.
        if downAt == nil && panSlot == nil {
            position = tipWasDown && tip ? smoother.next(target, at: t, amount: settings.smoothing) : target
        }
        if tipWasDown && !tip { release() }
        wheel?.update(target, at: t)
        if r.penButton != penButton && t - penChanged >= Self.bounceTime {
            penChanged = t
            if penButton != 0 { end(slot: 100 + penButton) }
            penButton = r.penButton
            if penButton != 0 { begin(buttons.penButtons[penButton - 1], slot: 100 + penButton, time: t) }
        }
        if panSlot != nil {
            if let p = panFrom, p != target { sink.pan(dx: target.x - p.x, dy: target.y - p.y) }
            panFrom = target; tipBlocked = tip
            return
        }
        if wheel != nil {
            tipBlocked = tip
            sink.move(to: position, held: nil, pressure: 0, clicks: 0)
            return
        }
        if !tip { tipBlocked = false }
        if tip && held == nil && !tipBlocked && guide.from == nil {
            if straightSlot != nil { guide.from = position; linePressures = [] }
        }
        if let from = guide.from {
            if tip { guide.to = Self.straight(from, target); linePressures.append(pressure); sink.move(to: position, held: nil, pressure: 0, clicks: 0) }
            else { drawLine(at: t) }
            return
        }
        if tip && held == nil && !tipBlocked { press(.left, by: 0, pressure: pressure, time: t) }
        else { sink.move(to: position, held: held, pressure: held == .left ? pressure : 0, clicks: clicks) }
    }

    /// Call often. Ends the stroke when the pen leaves.
    public func tick(at t: Double) { wheel?.update(penPoint, at: t); advance(to: t) }
    /// Without the wheel: at a report, the wheel must see the new place of the pen first.
    private func advance(to t: Double) {
        ink.time = t
        handleKeys(rawKeys, at: t)
        if drawing && ink.sheet.isFading { ink.sheet.tick(time: t); ink.changed() }
        ink.checkSnap()
        for (slot, w) in oldestFirst where t - w.since >= Self.holdTime { startHold(slot, at: t) }
        if t - lastSeen > Self.silence { leave(); touching = false; tipBlocked = false } // away = lifted
    }

    /// Releases everything and ends drawing: driver paused or quit.
    public func reset() { disconnect(); stopDrawing(); blockTip() }

    /// Releases everything: tablet unplugged, or the Mac sleeps. What is on the sheet stays.
    public func disconnect() {
        leave()
        keys = rawKeys; waiting = [:]
        for slot in pressed.keys.sorted() { end(slot: slot) }
        tipBlocked = touching // the rest of this stroke must not reach the app
        // `keys` and `last` stay: a button that is still down must not act again, and its release is not pen data.
    }

    private func leave() {
        guard inRange else { return }
        closeWheel()
        if penButton != 0 { end(slot: 100 + penButton); penButton = 0 }
        penChanged = -1
        release()
        drawLine(at: lastTime)
        inRange = false; panFrom = nil; tipBlocked = false
        sink.proximity(entering: false, at: position)
    }

    private func press(_ b: MouseButton, by: Int, pressure: Double, time t: Double) {
        guard held == nil else { return }
        let near = hypot(position.x - lastDown.at.x, position.y - lastDown.at.y) <= Self.doubleClickDistance
        clicks = b == .left && near && t - lastDown.time < Self.doubleClickTime ? clicks + 1 : 1
        lastDown = b == .left ? (t, position) : (-1, .zero)
        held = b; heldBy = by; downAt = position
        smoother.start(at: position, time: t)
        sink.button(b, down: true, at: position, pressure: pressure, clicks: clicks)
    }

    private func release() {
        guard let b = held else { return }
        if heldBy == 0 && downAt == nil { position = penPoint }
        held = nil; downAt = nil
        sink.button(b, down: false, at: position, pressure: 0, clicks: clicks)
    }

    private func handleKeys(_ now: UInt16, at t: Double) {
        if now != rawKeys { bounces += ((now ^ rawKeys) & (keys ^ rawKeys)).nonzeroBitCount; rawKeys = now }
        guard now != keys else { return }
        for (i, bit) in Report.keyOrder.enumerated() {
            let was = keys >> bit & 1 == 1, isDown = now >> bit & 1 == 1
            guard was != isDown, t - keyChanged[i] >= Self.bounceTime else { continue }
            keyChanged[i] = t; keys ^= 1 << bit
            if isDown && !was {
                let tap = buttons.tabletButtons[i], hold = buttons.holdButtons[i]
                if hold == .none || identifying { begin(tap, slot: i, time: t) } else { waiting[i] = (t, tap, hold) }
            }
            if was && !isDown {
                if let w = waiting[i] { begin(w.tap, slot: i, time: t); waiting[i] = nil }
                end(slot: i)
            }
        }
    }

    /// A fixed order, so the same presses always give the same result.
    private var oldestFirst: [(key: Int, value: (since: Double, tap: Action, hold: Action))] {
        waiting.isEmpty ? [] : waiting.sorted { ($0.value.since, $0.key) < ($1.value.since, $1.key) }
    }

    private func startHold(_ slot: Int, at t: Double) {
        guard let w = waiting[slot] else { return }
        begin(w.hold, slot: slot, time: t); waiting[slot] = nil
    }

    private func reportPressed() {
        let now = Set(pressed.keys).union(waiting.keys)
        if now != reported { reported = now; onPressed?(now) }
    }

    // MARK: Drawing on the screen

    public func stopDrawing() { if drawing { setDrawing(false, by: nil) } }

    /// Everything that is down ends on its own side. The buttons stay "down" for `onPressed`, but do nothing more.
    private func setDrawing(_ on: Bool, by slot: Int?) {
        closeWheel(); release(); drawLine(at: lastTime)
        for (s, a) in pressed.sorted(by: { $0.key < $1.key }) where s != slot { finish(a, slot: s); pressed[s] = Action.none }
        for s in waiting.keys where s != slot { pressed[s] = Action.none; waiting[s] = nil }
        blockTip()
        lastDown = (-1, .zero) // a tap on the sheet and a tap in the app are no double click
        drawing = on
        if on { ink.sheet = InkSheet() }
        onDrawing?(on)
        if on { ink.changed() }
    }

    /// A tip that touches now must lift before it can click again.
    private func blockTip() { tipBlocked = touching }

    // MARK: Wheel

    private func closeWheel() { wheel = nil; wheelSlot = nil }

    private func choose() {
        let action = wheel?.action
        closeWheel(); blockTip()
        switch action {
        case let .ink(c): ink.sheet.perform(c, time: ink.time); ink.changed()
        case .drawOnScreen: stopDrawing()
        default: break
        }
    }

    // MARK: Fine writing and straight lines

    /// In fine writing, the whole tablet covers a small area around the point where the pen was.
    private func aim(_ p: CGPoint) -> CGPoint {
        guard fineSlot != nil else { return p }
        let a = fineAnchor ?? p, k = Self.fineScale, s = mapping.screen
        if fineAnchor == nil {
            fineAnchor = a
            guide.area = CGRect(x: a.x + (s.minX - a.x) * k, y: a.y + (s.minY - a.y) * k, width: s.width * k, height: s.height * k)
        }
        return CGPoint(x: a.x + (p.x - a.x) * k, y: a.y + (p.y - a.y) * k)
    }

    /// Lines that are almost level or upright become exact.
    static func straight(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = abs(b.x - a.x), dy = abs(b.y - a.y), near = 0.07 // about 4 degrees
        if dy <= dx * near { return CGPoint(x: b.x, y: a.y) }
        if dx <= dy * near { return CGPoint(x: a.x, y: b.y) }
        return b
    }

    /// Sends the finished line to the app in one go. The pressure is the same along the line.
    private func drawLine(at t: Double) {
        guard let from = guide.from else { return }
        let to = guide.to ?? from, after = position
        guide.from = nil; guide.to = nil
        let steady = linePressures.sorted()[safe: linePressures.count / 2] ?? 0, length = hypot(to.x - from.x, to.y - from.y)
        position = from
        sink.move(to: from, held: nil, pressure: 0, clicks: 0)
        press(.left, by: 0, pressure: steady, time: t)
        if length > settings.tapSteadiness {
            let steps = max(Int(length / 4), 2)
            for i in 1...steps {
                let f = Double(i) / Double(steps)
                position = CGPoint(x: from.x + (to.x - from.x) * f, y: from.y + (to.y - from.y) * f)
                sink.move(to: position, held: .left, pressure: steady, clicks: clicks)
            }
        }
        release()
        position = after
    }

    /// Slots remember the action, so a settings change cannot leave a key stuck.
    private func begin(_ wanted: Action, slot: Int, time: Double) {
        let a = identifying ? .none : wanted
        pressed[slot] = a
        if slot < 100 && !identifying { onAction?(slot, a) }
        switch a {
        case .none: break
        case .rightClick: press(.right, by: slot + 1, pressure: 0, time: time)
        case .middleClick: press(.middle, by: slot + 1, pressure: 0, time: time)
        case .scrollUp: sink.scroll(lines: 3)
        case .scrollDown: sink.scroll(lines: -3)
        case .holdToScroll:
            guard panSlot == nil else { break }
            release(); panSlot = slot; panFrom = nil
        case .drawOnScreen: setDrawing(!drawing, by: slot)
        case let .ink(c): if drawing { ink.sheet.perform(c, time: ink.time); ink.changed() }
        case .wheel:
            guard drawing, inRange, wheel == nil else { break }
            release(); drawLine(at: time); blockTip()
            wheelSlot = slot; wheel = Wheel(at: penPoint, in: mapping.screen, time: time, setup: settings.wheel)
        case .straightLine: if straightSlot == nil { straightSlot = slot }
        case .fineArea: if fineSlot == nil { fineSlot = slot; fineAnchor = nil }
        case .nextScreen: release(); drawLine(at: time); blockTip(); sink.nextScreen()
        case let .key(code, flags, _, _): sink.key(code: code, flags: flags, down: true)
        }
    }

    private func end(slot: Int) {
        if let a = pressed.removeValue(forKey: slot) { finish(a, slot: slot) }
    }

    private func finish(_ a: Action, slot: Int) {
        if case let .key(code, flags, _, _) = a { sink.key(code: code, flags: flags, down: false) }
        if a == .rightClick || a == .middleClick, heldBy == slot + 1 { release() }
        if wheelSlot == slot { choose() }
        if straightSlot == slot { straightSlot = nil }
        if fineSlot == slot {
            // The pen point jumps back to the full screen, so a line must end first.
            if heldBy == 0 { release() }
            drawLine(at: lastTime); blockTip()
            fineSlot = nil; fineAnchor = nil; guide.area = nil
        }
        if panSlot == slot { panSlot = nil; panFrom = nil }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
