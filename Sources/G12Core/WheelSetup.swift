import CoreGraphics

/// The person's own wheel: what is in it, its size, its speed and its button. Rules 30 to 35: docs/ink.md.
public struct WheelSetup: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable, Identifiable { case color, tool, shape, width, edit
        public var id: String { rawValue }
        public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    public struct Group: Codable, Equatable {
        public let kind: Kind
        public var items: [Action]
        public var title: String { kind.title }
        public init(_ kind: Kind, _ items: [Action]) { self.kind = kind; self.items = items }
    }
    /// Limits that keep a straight move from a group to its items safe, at 50 points a second and faster.
    public static let sizes = 0.7...1.5, showTimes = 0.0...0.5, dwellTimes = 0.1...1.0, switchTimes = 0.1...0.5
    public static let standard = WheelSetup()
    /// Slots that can open the wheel: the pen buttons, and the tablet buttons that have no hold action while drawing.
    public static let buttons = [102, 101] + Settings.inkSet.holdButtons.indices.filter { Settings.inkSet.holdButtons[$0] == .none }

    /// Clockwise from the top. In each group, a straight move outward gives the item in the middle.
    public var groups: [Group] = Kind.allCases.map(Self.standardGroup)
    public var size = 1.0
    /// Seconds before the wheel is visible, before a group opens when the pen stays on it, and in another group's part of the first ring before an open wheel changes to it.
    public var showTime = 0.12, dwellTime = 0.25, switchTime = 0.1
    public var button = 102
    public init() {}

    public static func standardGroup(_ k: Kind) -> Group {
        let c: [InkCommand] = switch k {
        case .color: [.yellow, .black, .red, .blue, .green, .white]
        case .tool: [.marker, .pen, .eraser, .fading]
        case .shape: [.line, .arrow, .freehand, .box, .circle]
        case .width: [.thin, .medium, .thick, .extraThick]
        case .edit: [.redo, .undo, .clear]
        }
        return Group(k, c.map(Action.ink) + (k == .edit ? [.drawOnScreen] : []))
    }

    /// Distances from the center in screen points. No item is chosen inside `inner`.
    public var deadZone: Double { 24 * size }
    public var inner: Double { 76 * size }
    public var outer: Double { 150 * size }
    var groupAngle: Double { 360 / Double(groups.count) }
    static let itemAngle = 30.0

    /// Degrees clockwise from the top.
    public func angle(group: Int, item: Int? = nil) -> Double {
        let middle = (groups[group].items.count - 1) / 2
        return Double(group) * groupAngle + Double((item ?? middle) - middle) * Self.itemAngle
    }

    public var isValid: Bool {
        !groups.isEmpty && Set(groups.map(\.kind)).count == groups.count
            && groups.allSatisfy { g in !g.items.isEmpty && Set(g.items).count == g.items.count && Set(g.items).isSubset(of: Self.standardGroup(g.kind).items) }
            && Self.sizes.contains(size) && Self.showTimes.contains(showTime) && Self.dwellTimes.contains(dwellTime) && Self.switchTimes.contains(switchTime)
            && Self.buttons.contains(button)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ v: inout T) throws { v = try c.decodeIfPresent(T.self, forKey: k) ?? v }
        try read(.groups, &groups); try read(.size, &size); try read(.button, &button)
        try read(.showTime, &showTime); try read(.dwellTime, &dwellTime); try read(.switchTime, &switchTime)
        guard isValid else { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "The wheel has a value that is not permitted")) }
    }
}

public extension Settings {
    /// The buttons while drawing on the screen, with the wheel on the person's own button.
    var inkButtons: ButtonSet {
        var s = Self.inkSet
        switch wheel.button {
        case 102: break
        case 101: s.penButtons.swapAt(0, 1)
        case let slot where s.holdButtons.indices.contains(slot): s.holdButtons[slot] = .wheel; s.penButtons[1] = .ink(.redo)
        default: break
        }
        return s
    }
}
