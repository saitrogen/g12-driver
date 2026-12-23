import CoreGraphics

/// The menu around the pen while drawing on the screen. Rules: docs/ink.md.
public struct Wheel: Equatable {
    public struct Group: Equatable { public let title: String, items: [Action] }
    /// Clockwise from the top. In each group, a straight move outward gives the item at `middle`.
    public static let groups: [Group] = [
        Group(title: "Color", items: [.ink(.yellow), .ink(.black), .ink(.red), .ink(.blue), .ink(.green), .ink(.white)]),
        Group(title: "Tool", items: [.ink(.marker), .ink(.pen), .ink(.eraser), .ink(.fading)]),
        Group(title: "Shape", items: [.ink(.line), .ink(.arrow), .ink(.freehand), .ink(.box), .ink(.circle)]),
        Group(title: "Width", items: [.ink(.thin), .ink(.medium), .ink(.thick), .ink(.extraThick)]),
        Group(title: "Edit", items: [.ink(.redo), .ink(.undo), .ink(.clear), .drawOnScreen]),
    ]
    /// Distances from the center in screen points. No item is chosen inside `inner`.
    public static let deadZone = 24.0, inner = 76.0, outer = 150.0
    /// Seconds before the wheel is visible, and before a group opens when the pen stays on it.
    public static let showTime = 0.12, dwellTime = 0.25
    static let groupAngle = 72.0, itemAngle = 30.0

    public let center: CGPoint
    public private(set) var isVisible = false
    public private(set) var group: Int?, item: Int?
    /// The items of `group` are shown. The group then stays until the pen comes back to the dead zone.
    public private(set) var isOpen = false
    private let since: Double
    private var groupSince = 0.0
    /// At the edge of the screen, the wheel opens away from the pen. Nothing is chosen before the pen came to the inside.
    private var hasEntered = false

    init(at p: CGPoint, in screen: CGRect, time: Double) {
        func fit(_ v: Double, _ a: Double, _ b: Double) -> Double { b - a < 2 * Self.outer ? (a + b) / 2 : min(max(v, a + Self.outer), b - Self.outer) }
        center = CGPoint(x: fit(p.x, screen.minX, screen.maxX), y: fit(p.y, screen.minY, screen.maxY))
        since = time
        update(p, at: time)
    }

    public var action: Action? { group.flatMap { g in item.map { Self.groups[g].items[$0] } } }

    /// Degrees clockwise from the top.
    public static func angle(group: Int, item: Int? = nil) -> Double {
        let middle = (groups[group].items.count - 1) / 2
        return Double(group) * groupAngle + Double((item ?? middle) - middle) * itemAngle
    }

    mutating func update(_ p: CGPoint, at t: Double) {
        if t - since >= Self.showTime { isVisible = true }
        let dx = p.x - center.x, dy = p.y - center.y, r = hypot(dx, dy)
        if r < Self.inner { hasEntered = true }
        guard r >= Self.deadZone else { group = nil; item = nil; isOpen = false; return }
        guard hasEntered else { return }
        let angle = atan2(dx, -dy) * 180 / .pi
        if !isOpen {
            let g = Int(((angle + 360) / Self.groupAngle).rounded()) % Self.groups.count
            if g != group { group = g; groupSince = t }
            if r >= Self.inner || t - groupSince >= Self.dwellTime { isOpen = true }
        }
        item = nil
        guard isOpen, r >= Self.inner, let g = group else { return }
        let n = Self.groups[g].items.count, turn = (angle - Double(g) * Self.groupAngle).remainder(dividingBy: 360)
        let i = Int((turn / Self.itemAngle).rounded()) + (n - 1) / 2
        if (0..<n).contains(i) { item = i }
    }
}
