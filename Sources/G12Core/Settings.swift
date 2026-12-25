import CoreGraphics

public enum Action: Codable, Equatable, Hashable {
    case none, rightClick, middleClick, scrollUp, scrollDown
    /// While held, pen movement scrolls the page.
    case holdToScroll
    case nextScreen
    /// While held, each pen stroke becomes one straight line.
    case straightLine
    /// While held, the tablet covers a small part of the screen.
    case fineArea
    /// Starts and ends drawing on a clear sheet above all apps.
    case drawOnScreen
    case ink(InkCommand)
    /// While drawing on the screen: hold to open the wheel, release to choose.
    case wheel
    case key(code: UInt16, flags: UInt64, label: String, name: String? = nil)
}

/// Button changes for a group of apps. nil = same as everywhere else.
public struct Profile: Codable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var apps: [String] // bundle identifiers
    public var penButtons: [Action?] = Array(repeating: nil, count: 2)
    public var tabletButtons: [Action?] = Array(repeating: nil, count: 12)
    public var holdButtons: [Action?] = Array(repeating: nil, count: 12)
    public init(id: String, name: String, apps: [String]) { self.id = id; self.name = name; self.apps = apps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? [id] // version 1.1: one app, named by its id
        penButtons = try c.decodeIfPresent([Action?].self, forKey: .penButtons) ?? penButtons
        tabletButtons = (try c.decodeIfPresent([Action?].self, forKey: .tabletButtons) ?? tabletButtons).map { $0 == Preset.badZoomIn ? Preset.openBoardZoomIn : $0 }
        if let h = try c.decodeIfPresent([Action?].self, forKey: .holdButtons) { holdButtons = h }
        else if let p = Preset(rawValue: id) { holdButtons = p.holds(for: tabletButtons) }
    }

    public mutating func apply(_ p: Preset) { penButtons = p.penButtons; tabletButtons = p.tabletButtons; holdButtons = p.holdButtons }
}

public struct Settings: Codable, Equatable {
    /// Lower, upper.
    public var penButtons: [Action] = Preset.general.penButtons.map { $0 ?? .none }
    /// Row by row: left, right.
    public var tabletButtons: [Action] = Preset.general.tabletButtons
    /// What a tablet button does when it stays down. .none = the button has no second action.
    public var holdButtons: [Action] = Preset.general.holdButtons
    public var profiles: [Profile] = Preset.groups
    /// Show the name of a tablet button on the screen when it is pressed.
    public var showsNames = true
    /// Clockwise degrees: 0, 90, 180 or 270.
    public var rotation = 0
    /// Part of the tablet in use, centered, 0.3...1.
    public var areaScale = 1.0
    public var keepProportions = true
    /// Set by calibration.
    public var reach = Reach.full
    /// Display UUID. nil = main display, "all" = all displays.
    public var display: String?
    /// Raw pressure range for a full-pressure line. Higher = press harder.
    public var firmness = 384.0
    /// Points the pen can move during a tap before it becomes a drag.
    public var tapSteadiness = 2.0
    /// 0 = off, 1 = strongest.
    public var smoothing = 0.15
    /// The wheel for drawing on the screen.
    public var wheel = WheelSetup()
    /// 2 = drawing on the screen exists.
    var version = 2
    public init() {}

    /// Lower and upper pen button, then the tablet buttons row by row.
    public struct ButtonSet {
        public var penButtons, tabletButtons, holdButtons: [Action]
        public init(penButtons: [Action], tabletButtons: [Action], holdButtons: [Action]) {
            self.penButtons = penButtons; self.tabletButtons = tabletButtons; self.holdButtons = holdButtons
        }
    }
    /// The standard buttons while drawing on the screen, the same above every app. `inkButtons` has the wheel on the person's own button.
    public static let inkSet = ButtonSet(
        penButtons: [.ink(.undo), .wheel],
        tabletButtons: [.ink(.undo), .ink(.redo), .ink(.pen), .ink(.eraser), .ink(.marker), .ink(.fading), .ink(.red), .ink(.blue),
                        .ink(.thinner), .ink(.thicker), .ink(.clear), .drawOnScreen],
        holdButtons: [.none, .drawOnScreen, .straightLine, .none, .none, .none, .none, .none, .none, .fineArea, .none, .none])

    /// The defaults of version 1.0 and 1.1. Someone who never changed them gets the new ones.
    static let oldButtons: [Action] = {
        let cmd = CGEventFlags.maskCommand.rawValue, shift = CGEventFlags.maskShift.rawValue
        return [.key(code: 6, flags: cmd, label: "⌘Z"), .key(code: 6, flags: cmd | shift, label: "⇧⌘Z"), .scrollUp, .scrollDown,
                .key(code: 24, flags: cmd, label: "⌘="), .key(code: 27, flags: cmd, label: "⌘-")] + Array(repeating: .none, count: 6)
    }()

    /// Missing values keep their defaults, so files from older versions still load. Bad values are an error.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ v: inout T) throws { v = try c.decodeIfPresent(T.self, forKey: k) ?? v }
        try read(.penButtons, &penButtons); try read(.tabletButtons, &tabletButtons); try read(.profiles, &profiles)
        try read(.rotation, &rotation); try read(.areaScale, &areaScale); try read(.keepProportions, &keepProportions)
        if c.contains(.profiles) && !c.contains(.showsNames) {
            // From version 1.1, which had no ready-made groups. Apps with their own buttons keep them.
            let taken = Set(profiles.flatMap(\.apps))
            let ids = Set(profiles.map(\.id))
            profiles += Preset.groups.filter { !ids.contains($0.id) }.map { var g = $0; g.apps.removeAll(where: taken.contains); return g }
        }
        try read(.showsNames, &showsNames)
        if penButtons == [.rightClick, Self.oldButtons[0]] { penButtons = Preset.general.penButtons.map { $0 ?? .none } }
        if tabletButtons == Self.oldButtons { tabletButtons = Preset.general.tabletButtons }
        holdButtons = try c.decodeIfPresent([Action].self, forKey: .holdButtons) ?? Preset.general.holds(for: tabletButtons).map { $0 ?? .none }
        if !c.contains(.version) {
            // Older files get the new hold action where the button has none.
            if holdButtons.count == 12, holdButtons[1] == .none { holdButtons[1] = .drawOnScreen }
            for i in profiles.indices where profiles[i].holdButtons.count == 12 && profiles[i].tabletButtons.count == 12 {
                let own = profiles[i].holdButtons[1]
                if own == Action.none || (own == nil && profiles[i].tabletButtons[1] != nil) { profiles[i].holdButtons[1] = .drawOnScreen }
            }
        }
        try read(.reach, &reach)
        display = try c.decodeIfPresent(String.self, forKey: .display)
        try read(.firmness, &firmness); try read(.tapSteadiness, &tapSteadiness); try read(.smoothing, &smoothing); try read(.wheel, &wheel)
        let good = penButtons.count == 2 && tabletButtons.count == 12 && holdButtons.count == 12
            && profiles.allSatisfy { $0.penButtons.count == 2 && $0.tabletButtons.count == 12 && $0.holdButtons.count == 12 }
            && Set(profiles.map(\.id)).count == profiles.count
            && [0, 90, 180, 270].contains(rotation) && (0.3...1).contains(areaScale)
            && (200...750).contains(firmness) && (0...8).contains(tapSteadiness) && (0...1).contains(smoothing) && reach.isValid
        guard good else { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "A value is out of range")) }
    }

    public func profile(for app: String?) -> Profile? { profiles.first { p in app.map(p.apps.contains) ?? false } }

    /// The settings with the buttons of one app put in place.
    public func resolved(for app: String?) -> Settings {
        guard let p = profile(for: app) else { return self }
        var s = self
        s.penButtons = zip(p.penButtons, penButtons).map { $0 ?? $1 }
        s.tabletButtons = zip(p.tabletButtons, tabletButtons).map { $0 ?? $1 }
        // A button with its own short press does not take the hold action of the other apps.
        s.holdButtons = (0..<12).map { p.holdButtons[$0] ?? (p.tabletButtons[$0] == nil ? holdButtons[$0] : .none) }
        return s
    }
}
