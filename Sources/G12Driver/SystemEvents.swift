import CoreGraphics
import G12Core

/// Posts real macOS tablet, mouse and keyboard events. The tablet fields match the old driver.
final class SystemEvents: EventSink {
    private let source = CGEventSource(stateID: .hidSystemState)
    private let deviceID: Int64 = 0x81
    var onNextScreen: (() -> Void)?
    /// Marks each key that comes from the tablet, so the tutorial can tell it from the real keyboard.
    static let mark: Int64 = 0x08F26811
    private var rest = CGPoint.zero // scroll events take whole points only

    func proximity(entering: Bool, at p: CGPoint) {
        guard let e = CGEvent(source: source) else { return }
        e.type = .tabletProximity
        e.location = p
        e.setIntegerValueField(.tabletProximityEventVendorID, value: 0x08F2)
        e.setIntegerValueField(.tabletProximityEventTabletID, value: 1)
        e.setIntegerValueField(.tabletProximityEventPointerID, value: 3)
        e.setIntegerValueField(.tabletProximityEventDeviceID, value: deviceID)
        e.setIntegerValueField(.tabletProximityEventVendorPointerType, value: 0x812)
        e.setIntegerValueField(.tabletProximityEventVendorPointerSerialNumber, value: 1)
        e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: 0xDC7)
        e.setIntegerValueField(.tabletProximityEventPointerType, value: 1) // pen
        e.setIntegerValueField(.tabletProximityEventEnterProximity, value: entering ? 1 : 0)
        e.post(tap: .cghidEventTap)
    }

    func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) {
        let type: CGEventType = switch held {
        case nil: .mouseMoved
        case .left: .leftMouseDragged
        case .right: .rightMouseDragged
        case .middle: .otherMouseDragged
        }
        post(type, held ?? .left, p, pressure, held == nil ? 0 : clicks, tip: held == .left)
    }

    func button(_ b: MouseButton, down: Bool, at p: CGPoint, pressure: Double, clicks: Int) {
        let type: CGEventType = switch b {
        case .left: down ? .leftMouseDown : .leftMouseUp
        case .right: down ? .rightMouseDown : .rightMouseUp
        case .middle: down ? .otherMouseDown : .otherMouseUp
        }
        post(type, b, p, pressure, clicks, tip: b == .left && down)
    }

    private func post(_ type: CGEventType, _ b: MouseButton, _ p: CGPoint, _ pressure: Double, _ clicks: Int, tip: Bool) {
        guard let button = CGMouseButton(rawValue: UInt32(b.rawValue)),
              let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        e.setDoubleValueField(.mouseEventPressure, value: pressure)
        e.setIntegerValueField(.mouseEventSubtype, value: 1) // tablet point
        e.setIntegerValueField(.tabletEventPointX, value: Int64(p.x))
        e.setIntegerValueField(.tabletEventPointY, value: Int64(p.y))
        e.setIntegerValueField(.tabletEventPointButtons, value: tip ? 1 : 0)
        e.setDoubleValueField(.tabletEventPointPressure, value: pressure)
        e.setIntegerValueField(.tabletEventDeviceID, value: deviceID)
        e.post(tap: .cghidEventTap)
    }

    func key(code: UInt16, flags: UInt64, down: Bool) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        e.flags = CGEventFlags(rawValue: flags)
        e.setIntegerValueField(.eventSourceUserData, value: Self.mark)
        e.post(tap: .cghidEventTap)
    }

    func scroll(lines: Int) {
        CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: Int32(lines), wheel2: 0, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    func pan(dx: Double, dy: Double) {
        rest.x += dx; rest.y += dy
        let x = rest.x.rounded(.towardZero), y = rest.y.rounded(.towardZero)
        guard x != 0 || y != 0 else { return }
        rest.x -= x; rest.y -= y
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    /// After a crash, a mouse button or key can still be down for macOS. Lets go of it.
    func releaseAll(keys: Set<UInt16>) {
        let p = CGEvent(source: nil)?.location ?? .zero
        for b in [MouseButton.left, .right, .middle] {
            guard let c = CGMouseButton(rawValue: UInt32(b.rawValue)), CGEventSource.buttonState(.combinedSessionState, button: c) else { continue }
            button(b, down: false, at: p, pressure: 0, clicks: 1); Log.write("Released mouse button \(b.rawValue)")
        }
        for k in keys where CGEventSource.keyState(.combinedSessionState, key: k) { key(code: k, flags: 0, down: false); Log.write("Released a key") }
    }

    func nextScreen() { onNextScreen?() }
}
