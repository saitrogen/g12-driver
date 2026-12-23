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
    /// Seconds in another group's part of the first ring before an open wheel changes to it.
    public static let switchTime = 0.1
    /// Degrees past the border of a group before it can change.
    static let borderSlack = 4.0
    /// The pen rests (at most `restSlack` points from its place `switchTime` ago) or goes round (at most `outwardSlack` farther out than at its last place `roundTravel` away).
    static let restSlack = 3.0, roundTravel = 12.0, outwardSlack = 2.0, trailTime = 1.0
    static let groupAngle = 72.0, itemAngle = 30.0

    public let center: CGPoint
    public private(set) var isVisible = false
    public private(set) var group: Int?, item: Int?
    /// The items of `group` are shown. In the first ring, the pen can change to another group.
    public private(set) var isOpen = false
    private let since: Double
    private var groupSince = 0.0
    /// The pen in the part of another group while the wheel is open, back to `trailTime` ago.
    private struct Trail { var group: Int, points: [(at: CGPoint, time: Double)] }
    private var trail: Trail?
    /// At the edge of the screen, the wheel opens away from the pen. Nothing is chosen before the pen came to the inside.
    private var hasEntered = false

    public init(at p: CGPoint, in screen: CGRect, time: Double) {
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

    public mutating func update(_ p: CGPoint, at t: Double) {
        if t - since >= Self.showTime { isVisible = true }
        let dx = p.x - center.x, dy = p.y - center.y, r = hypot(dx, dy)
        if r < Self.inner { hasEntered = true }
        guard r >= Self.deadZone else { group = nil; item = nil; trail = nil; isOpen = false; return }
        guard hasEntered else { return }
        let angle = atan2(dx, -dy) * 180 / .pi
        let g = Int(((angle + 360) / Self.groupAngle).rounded()) % Self.groups.count
        if isOpen { change(to: g, angle: angle, r: r, pen: p, at: t) } else {
            if g != group { group = g; groupSince = t }
            if r >= Self.inner || t - groupSince >= Self.dwellTime { isOpen = true }
        }
        item = nil
        guard isOpen, r >= Self.inner, let g = group else { return }
        let n = Self.groups[g].items.count, turn = (angle - Double(g) * Self.groupAngle).remainder(dividingBy: 360)
        let i = Int((turn / Self.itemAngle).rounded()) + (n - 1) / 2
        if (0..<n).contains(i) { item = i }
    }

    /// A pen that goes outward across the neighbor is on its way to an item at the side. Only a pen that rests or goes round changes the group.
    private mutating func change(to g: Int, angle: Double, r: Double, pen p: CGPoint, at t: Double) {
        guard r < Self.inner, let now = group, abs((angle - Double(now) * Self.groupAngle).remainder(dividingBy: 360)) > Self.groupAngle / 2 + Self.borderSlack else { trail = nil; return }
        var points = trail?.group == g ? trail!.points : []
        points.append((p, t))
        points.removeAll { t - $0.time > Self.trailTime }
        trail = Trail(group: g, points: points)
        func way(_ q: CGPoint) -> Double { hypot(p.x - q.x, p.y - q.y) }
        guard let last = points.lastIndex(where: { t - $0.time >= Self.switchTime }) else { return }
        let far = points[...last].last { way($0.at) >= Self.roundTravel }
        let goesRound = far.map { r - hypot($0.at.x - center.x, $0.at.y - center.y) <= Self.outwardSlack } ?? false
        if way(points[last].at) <= Self.restSlack || goesRound { group = g; groupSince = t; trail = nil }
    }

    /// Only what the picture shows, so a moving pen does not draw the same wheel again.
    public static func == (a: Wheel, b: Wheel) -> Bool {
        a.center == b.center && a.isVisible == b.isVisible && a.isOpen == b.isOpen && a.group == b.group && a.item == b.item
    }
}
