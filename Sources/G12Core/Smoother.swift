import CoreGraphics
import Foundation

/// Removes shake from a line (a "1 euro" filter): strong when the pen is slow, weak when it is fast.
struct Smoother {
    /// The line is never more than this many points behind the pen at full strength.
    static let maxLag = 15.0
    private var point = CGPoint.zero, raw = CGPoint.zero, speed = 0.0, time = 0.0

    mutating func start(at p: CGPoint, time t: Double) { point = p; raw = p; speed = 0; time = t }

    mutating func next(_ p: CGPoint, at t: Double, amount: Double) -> CGPoint {
        let dt = max(t - time, 0.001)
        speed += (hypot(p.x - raw.x, p.y - raw.y) / dt - speed) * Self.weight(cutoff: 5, dt)
        raw = p; time = t
        guard amount > 0 else { point = p; return p }
        let lag = Self.maxLag * amount
        let k = Self.weight(cutoff: 1.5 + 8.5 * (1 - amount) + speed / (2 * .pi * lag), dt)
        point.x += (p.x - point.x) * k; point.y += (p.y - point.y) * k
        let behind = hypot(p.x - point.x, p.y - point.y)
        if behind > lag {
            point.x = p.x + (point.x - p.x) * lag / behind
            point.y = p.y + (point.y - p.y) * lag / behind
        }
        return point
    }

    private static func weight(cutoff: Double, _ dt: Double) -> Double { let a = 2 * .pi * cutoff * dt; return a / (a + 1) }
}
