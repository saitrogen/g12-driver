import CoreGraphics
import G12Core

/// Posts real macOS tablet, mouse and keyboard events. The tablet fields match the old driver.
final class SystemEvents: EventSink {
    private let source = CGEventSource(stateID: .hidSystemState)
    private let deviceID: Int64 = 0x81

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
        e.post(tap: .cghidEventTap)
    }

    func scroll(lines: Int) {
        CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: Int32(lines), wheel2: 0, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }
}
