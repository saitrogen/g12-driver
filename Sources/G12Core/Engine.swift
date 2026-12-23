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

/// Turns reports into events. Use from one thread only.
public final class Engine {
    // The pen touches below 1450. It lifts only above 1470, so light writing does not break up.
    static let touch = 1450, lift = 1470
    static let doubleClickTime = 0.4, doubleClickDistance = 8.0
    /// The tablet sends nothing when the pen leaves, so silence means "gone".
    public static let silence = 0.1
    /// Tablet buttons repeat the last pen position. Only close reports or new values prove that the pen is there.
    static let streamGap = 0.03

    public var settings: Settings
    public var mapping: Mapping
    /// Buttons report through `onPressed` but do nothing, so the settings window can show which one is pressed.
    public var identifying = false
    /// Slots that are down: 0-11 = tablet buttons, 101 and 102 = pen buttons.
    public var onPressed: ((Set<Int>) -> Void)?
    unowned let sink: EventSink

    var last: Report?, lastTime = -1.0, lastSeen = -1.0
    public private(set) var inRange = false
    var held: MouseButton?, heldBy = 0 // 0 = tip, else pen button number
    var penButton = 0, keys: UInt16 = 0
    var position = CGPoint.zero, downAt: CGPoint?
    var clicks = 0, lastDown = (time: -1.0, at: CGPoint.zero)
    var pressed: [Int: Action] = [:] { didSet { if pressed.count != oldValue.count { onPressed?(Set(pressed.keys)) } } }
    var smoother = Smoother()
    var panSlot: Int?, panFrom: CGPoint?
    /// The tip must lift before it can click again (after a scroll or a screen change).
    var tipBlocked = false

    public init(settings: Settings, mapping: Mapping, sink: EventSink) {
        self.settings = settings; self.mapping = mapping; self.sink = sink
    }

    public func handle(_ r: Report, at t: Double) {
        let previous = last, gap = t - lastTime
        last = r; lastTime = t
        handleKeys(r.keys)
        let changed = previous.map { $0.x != r.x || $0.y != r.y || $0.raw != r.raw || $0.penButton != r.penButton } ?? (r.keys == 0)
        guard changed || (gap < Self.streamGap && inRange) else { return }
        lastSeen = t

        let target = mapping.point(x: r.x, y: r.y)
        if !inRange { inRange = true; position = target; sink.proximity(entering: true, at: target) }
        let pressure = min(max(Double(Self.touch - r.raw) / settings.firmness, 0), 1)

        if let start = downAt, hypot(target.x - start.x, target.y - start.y) > settings.tapSteadiness { downAt = nil }
        let tipWasDown = held != nil && heldBy == 0
        let tip = r.raw < (tipWasDown || tipBlocked ? Self.lift : Self.touch)
        // The first and last points of a line are exact. Only the points between them are smoothed.
        if downAt == nil && panSlot == nil {
            position = tipWasDown && tip ? smoother.next(target, at: t, amount: settings.smoothing) : target
        }
        if tipWasDown && !tip { release() }
        if r.penButton != penButton {
            if penButton != 0 { end(slot: 100 + penButton) }
            penButton = r.penButton
            if penButton != 0 { begin(settings.penButtons[penButton - 1], slot: 100 + penButton, time: t) }
        }
        if panSlot != nil {
            if let p = panFrom, p != target { sink.pan(dx: target.x - p.x, dy: target.y - p.y) }
            panFrom = target; tipBlocked = tip
            return
        }
        if !tip { tipBlocked = false }
        if tip && held == nil && !tipBlocked { press(.left, by: 0, pressure: pressure, time: t) }
        else { sink.move(to: position, held: held, pressure: held == .left ? pressure : 0, clicks: clicks) }
    }

    /// Call often. Ends the stroke when the pen leaves.
    public func tick(at t: Double) {
        if inRange && t - lastSeen > Self.silence { leave() }
    }

    /// Releases everything: tablet unplugged, driver paused or quit.
    public func reset() {
        leave()
        for slot in pressed.keys.sorted() { end(slot: slot) }
        keys = 0; last = nil
    }

    private func leave() {
        guard inRange else { return }
        if penButton != 0 { end(slot: 100 + penButton); penButton = 0 }
        release()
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
        held = nil; downAt = nil
        sink.button(b, down: false, at: position, pressure: 0, clicks: clicks)
    }

    private func handleKeys(_ now: UInt16) {
        guard now != keys else { return }
        for (i, bit) in Report.keyOrder.enumerated() {
            let was = keys >> bit & 1 == 1, isDown = now >> bit & 1 == 1
            if isDown && !was { begin(settings.tabletButtons[i], slot: i, time: lastTime) }
            if was && !isDown { end(slot: i) }
        }
        keys = now
    }

    /// Slots remember the action, so a settings change cannot leave a key stuck.
    private func begin(_ wanted: Action, slot: Int, time: Double) {
        let a = identifying ? .none : wanted
        pressed[slot] = a
        switch a {
        case .none: break
        case .rightClick: press(.right, by: slot + 1, pressure: 0, time: time)
        case .middleClick: press(.middle, by: slot + 1, pressure: 0, time: time)
        case .scrollUp: sink.scroll(lines: 3)
        case .scrollDown: sink.scroll(lines: -3)
        case .holdToScroll:
            guard panSlot == nil else { break }
            release(); panSlot = slot; panFrom = nil
        case .nextScreen: release(); tipBlocked = true; sink.nextScreen()
        case let .key(code, flags, _, _): sink.key(code: code, flags: flags, down: true)
        }
    }

    private func end(slot: Int) {
        guard let a = pressed.removeValue(forKey: slot) else { return }
        if case let .key(code, flags, _, _) = a { sink.key(code: code, flags: flags, down: false) }
        if a == .rightClick || a == .middleClick, heldBy == slot + 1 { release() }
        if panSlot == slot { panSlot = nil; panFrom = nil }
    }
}
