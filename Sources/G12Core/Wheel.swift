import CoreGraphics

/// The menu around the pen while drawing on the screen. Rules: docs/ink.md.
public struct Wheel: Equatable {
    public typealias Group = WheelSetup.Group
    /// The values of the standard wheel.
    public static var groups: [Group] { WheelSetup.standard.groups }
    public static var deadZone: Double { WheelSetup.standard.deadZone }
    public static var inner: Double { WheelSetup.standard.inner }
    public static var outer: Double { WheelSetup.standard.outer }
    public static var showTime: Double { WheelSetup.standard.showTime }
    public static var dwellTime: Double { WheelSetup.standard.dwellTime }
    public static var switchTime: Double { WheelSetup.standard.switchTime }
    public static func angle(group: Int, item: Int? = nil) -> Double { WheelSetup.standard.angle(group: group, item: item) }
    /// Degrees past the border of a group before it can change.
    static let borderSlack = 4.0
    /// In points of a wheel with size 1. The pen rests (at most `restSlack` from its place `switchTime` ago) or goes round (at most `outwardSlack` farther out than at its last place `roundTravel` away).
    static let restSlack = 3.0, roundTravel = 12.0, outwardSlack = 2.0, trailTime = 1.0

    public let setup: WheelSetup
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

    public init(at p: CGPoint, in screen: CGRect, time: Double, setup: WheelSetup = .standard) {
        self.setup = setup
        let outer = setup.outer
        func fit(_ v: Double, _ a: Double, _ b: Double) -> Double { b - a < 2 * outer ? (a + b) / 2 : min(max(v, a + outer), b - outer) }
        center = CGPoint(x: fit(p.x, screen.minX, screen.maxX), y: fit(p.y, screen.minY, screen.maxY))
        since = time
        update(p, at: time)
    }

    public var action: Action? { group.flatMap { g in item.map { setup.groups[g].items[$0] } } }

    public mutating func update(_ p: CGPoint, at t: Double) {
        if t - since >= setup.showTime { isVisible = true }
        let dx = p.x - center.x, dy = p.y - center.y, r = hypot(dx, dy)
        if r < setup.inner { hasEntered = true }
        guard r >= setup.deadZone else { group = nil; item = nil; trail = nil; isOpen = false; return }
        guard hasEntered else { return }
        let angle = atan2(dx, -dy) * 180 / .pi
        let g = Int(((angle + 360) / setup.groupAngle).rounded()) % setup.groups.count
        if isOpen { change(to: g, angle: angle, r: r, pen: p, at: t) } else {
            if g != group { group = g; groupSince = t }
            if r >= setup.inner || t - groupSince >= setup.dwellTime { isOpen = true }
        }
        item = nil
        guard isOpen, r >= setup.inner, let g = group else { return }
        let n = setup.groups[g].items.count, turn = (angle - Double(g) * setup.groupAngle).remainder(dividingBy: 360)
        let i = Int((turn / WheelSetup.itemAngle).rounded()) + (n - 1) / 2
        if (0..<n).contains(i) { item = i }
    }

    /// A pen that goes outward across the neighbor is on its way to an item at the side. Only a pen that rests or goes round changes the group.
    private mutating func change(to g: Int, angle: Double, r: Double, pen p: CGPoint, at t: Double) {
        guard r < setup.inner, let now = group, abs((angle - Double(now) * setup.groupAngle).remainder(dividingBy: 360)) > setup.groupAngle / 2 + Self.borderSlack else { trail = nil; return }
        var points = trail?.group == g ? trail!.points : []
        points.append((p, t))
        points.removeAll { t - $0.time > Self.trailTime }
        trail = Trail(group: g, points: points)
        func way(_ q: CGPoint) -> Double { hypot(p.x - q.x, p.y - q.y) }
        guard let last = points.lastIndex(where: { t - $0.time >= setup.switchTime }) else { return }
        let far = points[...last].last { way($0.at) >= Self.roundTravel * setup.size }
        let goesRound = far.map { r - hypot($0.at.x - center.x, $0.at.y - center.y) <= Self.outwardSlack * setup.size } ?? false
        if way(points[last].at) <= Self.restSlack * setup.size || goesRound { group = g; groupSince = t; trail = nil }
    }

    /// Only what the picture shows, so a moving pen does not draw the same wheel again.
    public static func == (a: Wheel, b: Wheel) -> Bool {
        a.center == b.center && a.setup == b.setup && a.isVisible == b.isVisible && a.isOpen == b.isOpen && a.group == b.group && a.item == b.item
    }
}
