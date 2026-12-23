import CoreGraphics

public enum InkShape: Equatable, Sendable { case line, arrow, box, circle }

/// Makes clean shapes, and finds the shape that a rough stroke wants to be.
enum Shape {
    /// The points of a clean shape between two points. For `box` and `circle` these are opposite corners.
    static func points(_ s: InkShape, from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        guard hypot(b.x - a.x, b.y - a.y) >= 4 else { return [a] }
        switch s {
        case .line: return [a, Engine.straight(a, b)]
        case .arrow:
            let b = Engine.straight(a, b), length = hypot(b.x - a.x, b.y - a.y), head = min(max(length * 0.2, 10), 30), back = atan2(a.y - b.y, a.x - b.x)
            func side(_ turn: Double) -> CGPoint { CGPoint(x: b.x + head * cos(back + turn), y: b.y + head * sin(back + turn)) }
            return [a, b, side(0.5), b, side(-0.5)]
        case .box:
            let b = even(a, b, within: 0.1)
            return [a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y), a]
        case .circle:
            let b = even(a, b, within: 0.2), rx = abs(b.x - a.x) / 2, ry = abs(b.y - a.y) / 2
            return (0...64).map { let t = Double($0 % 64) / 64 * 2 * .pi; return CGPoint(x: (a.x + b.x) / 2 + rx * cos(t), y: (a.y + b.y) / 2 + ry * sin(t)) }
        }
    }

    /// Almost square becomes square, so almost round becomes round.
    private static func even(_ a: CGPoint, _ b: CGPoint, within: Double) -> CGPoint {
        let w = abs(b.x - a.x), h = abs(b.y - a.y)
        guard abs(w - h) <= max(w, h) * within else { return b }
        let m = (w + h) / 2
        return CGPoint(x: a.x + (b.x < a.x ? -m : m), y: a.y + (b.y < a.y ? -m : m))
    }

    /// nil = this is no known shape, or it is too small.
    static func recognize(_ all: [CGPoint]) -> [CGPoint]? {
        guard all.count > 2, let a = all.first, let z = all.last else { return nil }
        let box = all.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }, size = hypot(box.width, box.height)
        guard size >= 30 else { return nil }
        func far(_ p: CGPoint, _ q: CGPoint) -> Double { hypot(p.x - q.x, p.y - q.y) }
        // Points that are very close together only show how the hand shakes.
        let step = max(6, size * 0.03)
        var p = [a]
        for q in all where far(q, p[p.count - 1]) >= step { p.append(q) }
        p.append(z)
        func path(_ p: ArraySlice<CGPoint>) -> Double { zip(p, p.dropFirst()).reduce(0) { $0 + far($1.0, $1.1) } }
        func isLine(_ p: ArraySlice<CGPoint>, slack: Double) -> Bool {
            guard let a = p.first, let b = p.last else { return false }
            let d = far(a, b)
            return d > 0 && path(p) <= d * slack && p.allSatisfy { Engine.distanceToLine($0, a, b) <= max(4, d * 0.06) }
        }
        if isLine(p[...], slack: 1.35) { return points(.line, from: a, to: z) }

        // An arrow in one stroke: a straight line to the tip, then one or two short lines back.
        // The pen can pass the tip more than once: the shaft ends at the first time.
        let end = all.max { far(a, $0) < far(a, $1) }!, length = far(a, end)
        let tip = p.firstIndex { far($0, end) <= step * 1.5 } ?? p.count - 1, head = p[tip...]
        if isLine(p[...tip], slack: 1.15), path(head) >= length * 0.1, head.allSatisfy({ far($0, end) <= max(length * 0.45, 12) }) { return points(.arrow, from: a, to: end) }

        let whole = path(p[...])
        guard far(a, z) <= whole * 0.2, min(box.width, box.height) >= 12 else { return nil }
        // How far the points are from the ellipse and from the box with the same size. 0 = exactly on it, 1 = in the center.
        var round = 0.0, square = 0.0, weight = 0.0
        for (q, r) in zip(p, p.dropFirst()) {
            let w = far(q, r), x = abs(r.x - box.midX) / (box.width / 2), y = abs(r.y - box.midY) / (box.height / 2)
            round += w * abs(hypot(x, y) - 1); square += w * (1 - max(x, y)); weight += w
        }
        guard min(round, square) <= weight * 0.12, whole <= (box.width + box.height) * 2.6 else { return nil }
        let corner = CGPoint(x: box.minX, y: box.minY), other = CGPoint(x: box.maxX, y: box.maxY)
        return points(round < square ? .circle : .box, from: corner, to: other)
    }
}

extension Engine {
    /// Shortest distance from a point to the line a-b.
    static func distanceToLine(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double { InkSheet.distance(a, b, p, p) }
}
