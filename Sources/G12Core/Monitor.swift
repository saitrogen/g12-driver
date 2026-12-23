/// The part of the tablet that the pen really reaches, in tablet units. Calibration measures it.
public struct Reach: Codable, Equatable, Sendable {
    public static let full = Reach(left: 0, right: 4096, top: 0, bottom: 4096)
    /// A real edge is at most this far from the ideal one. More means that the pen did not go to the edge.
    static let tolerance = 400
    public var left, right, top, bottom: Int
    public init(left: Int, right: Int, top: Int, bottom: Int) { self.left = left; self.right = right; self.top = top; self.bottom = bottom }
    public var isValid: Bool {
        let near = 0...Self.tolerance, far = (4096 - Self.tolerance)...4096
        return near.contains(left) && near.contains(top) && far.contains(right) && far.contains(bottom)
    }
}

/// Measures how well the tablet sends its data. It never changes what the pen does.
public struct PenMonitor: Equatable, Sendable {
    /// Normal time between two reports.
    public static let period = 0.006
    public private(set) var reports = 0
    /// Reports that did not come while the pen was writing, and the longest gap there in seconds.
    public private(set) var lost = 0, longestGap = 0.0
    /// Time from the USB system to the driver, in seconds.
    public private(set) var longestDelay = 0.0
    /// Lowest `raw` value = hardest press.
    public private(set) var hardest: Int?
    /// Where the pen was. nil = no report yet.
    public private(set) var reach: Reach?
    private var delays = 0.0, streamed = 0.0, steps = 0
    private var before: (time: Double, touching: Bool)?

    public init() {}
    /// Reports for each second while the pen is near. 0 = not known.
    public var rate: Double { streamed > 0 ? Double(steps) / streamed : 0 }
    public var averageDelay: Double { reports > 0 ? delays / Double(reports) : 0 }

    public mutating func add(_ r: Report, at t: Double, delay: Double) {
        let touching = r.raw < Engine.touch
        if let b = before, t > b.time, t - b.time <= Engine.silence {
            let gap = t - b.time
            steps += 1; streamed += gap
            if touching && b.touching {
                longestGap = max(longestGap, gap)
                if gap > Self.period * 1.5 { lost += max(Int((gap / Self.period).rounded()) - 1, 1) }
            }
        }
        before = (t, touching)
        reports += 1; delays += delay; longestDelay = max(longestDelay, delay)
        hardest = min(hardest ?? r.raw, r.raw)
        let x = min(max(r.x, 0), 4096), y = min(max(r.y, 0), 4096), a = reach ?? Reach(left: x, right: x, top: y, bottom: y)
        reach = Reach(left: min(a.left, x), right: max(a.right, x), top: min(a.top, y), bottom: max(a.bottom, y))
    }

    public static func == (a: Self, b: Self) -> Bool { a.reports == b.reports && a.lost == b.lost && a.streamed == b.streamed && a.reach == b.reach }
}
