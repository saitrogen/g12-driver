import CoreGraphics

public enum Action: Codable, Equatable, Hashable {
    case none, rightClick, middleClick, scrollUp, scrollDown
    /// While held, pen movement scrolls the page.
    case holdToScroll
    case nextScreen
    case key(code: UInt16, flags: UInt64, label: String, name: String? = nil)
}

/// Button changes for a group of apps. nil = same as everywhere else.
public struct Profile: Codable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var apps: [String] // bundle identifiers
    public var penButtons: [Action?] = Array(repeating: nil, count: 2)
    public var tabletButtons: [Action?] = Array(repeating: nil, count: 12)
    public init(id: String, name: String, apps: [String]) { self.id = id; self.name = name; self.apps = apps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? [id] // version 1.1: one app, named by its id
        penButtons = try c.decode([Action?].self, forKey: .penButtons)
        tabletButtons = try c.decode([Action?].self, forKey: .tabletButtons)
    }

    public mutating func apply(_ p: Preset) { penButtons = p.penButtons; tabletButtons = p.tabletButtons }
}

public struct Settings: Codable, Equatable {
    /// Lower, upper.
    public var penButtons: [Action] = Preset.general.penButtons.map { $0 ?? .none }
    /// Row by row: left, right.
    public var tabletButtons: [Action] = Preset.general.tabletButtons
    public var profiles: [Profile] = Preset.groups
    /// Show the name of a tablet button on the screen when it is pressed.
    public var showsNames = true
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
    /// 0 = off, 1 = strongest.
    public var smoothing = 0.15
    public init() {}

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
            profiles += Preset.groups.map { var g = $0; g.apps.removeAll(where: taken.contains); return g }
        }
        for i in profiles.indices {
            profiles[i].tabletButtons = profiles[i].tabletButtons.map { $0 == Preset.badZoomIn ? Preset.openBoardZoomIn : $0 }
        }
        try read(.showsNames, &showsNames)
        if penButtons == [.rightClick, Self.oldButtons[0]] { penButtons = Preset.general.penButtons.map { $0 ?? .none } }
        if tabletButtons == Self.oldButtons { tabletButtons = Preset.general.tabletButtons }
        display = try c.decodeIfPresent(String.self, forKey: .display)
        try read(.firmness, &firmness); try read(.tapSteadiness, &tapSteadiness); try read(.smoothing, &smoothing)
        let good = penButtons.count == 2 && tabletButtons.count == 12
            && profiles.allSatisfy { $0.penButtons.count == 2 && $0.tabletButtons.count == 12 }
            && Set(profiles.map(\.id)).count == profiles.count
            && [0, 90, 180, 270].contains(rotation) && (0.3...1).contains(areaScale)
            && (200...750).contains(firmness) && (0...8).contains(tapSteadiness) && (0...1).contains(smoothing)
        guard good else { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "A value is out of range")) }
    }

    public func profile(for app: String?) -> Profile? { profiles.first { p in app.map(p.apps.contains) ?? false } }

    /// The settings with the buttons of one app put in place.
    public func resolved(for app: String?) -> Settings {
        guard let p = profile(for: app) else { return self }
        var s = self
        s.penButtons = zip(p.penButtons, penButtons).map { $0 ?? $1 }
        s.tabletButtons = zip(p.tabletButtons, tabletButtons).map { $0 ?? $1 }
        return s
    }
}
