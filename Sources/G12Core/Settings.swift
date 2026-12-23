import CoreGraphics

public enum Action: Codable, Equatable, Hashable {
    case none, rightClick, middleClick, scrollUp, scrollDown
    case key(code: UInt16, flags: UInt64, label: String)
}

public struct Settings: Codable, Equatable {
    /// Lower, upper.
    public var penButtons: [Action] = [.rightClick, .key(code: 6, flags: Self.cmd, label: "⌘Z")]
    /// Top to bottom.
    public var tabletButtons: [Action] = [
        .key(code: 6, flags: cmd, label: "⌘Z"), .key(code: 6, flags: cmd | shift, label: "⇧⌘Z"),
        .scrollUp, .scrollDown,
        .key(code: 24, flags: cmd, label: "⌘="), .key(code: 27, flags: cmd, label: "⌘-"),
    ] + Array(repeating: .none, count: 6)
    /// Clockwise degrees: 0, 90, 180 or 270.
    public var rotation = 0
    /// Part of the tablet in use, centered, 0.3...1.
    public var areaScale = 1.0
    public var keepProportions = true
    /// Display UUID. nil = main display, "all" = all displays.
    public var display: String?
    /// Raw pressure range for a full-pressure line. Higher = press harder.
    public var firmness = 384.0
    /// Points the pen can move during a tap before it becomes a drag.
    public var tapSteadiness = 2.0
    public init() {}

    static let cmd = CGEventFlags.maskCommand.rawValue, shift = CGEventFlags.maskShift.rawValue
}
