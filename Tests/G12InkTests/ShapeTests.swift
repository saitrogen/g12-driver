import XCTest
import G12Core

/// The clean outline from `a` to `b`, without an arrow head.
func shapeOutline(_ s: InkShape, _ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
    if hypot(b.x - a.x, b.y - a.y) < 4 { return [a] }
    switch s {
    case .line, .arrow: return [a, b]
    case .box: return [a, P(b.x, a.y), b, P(a.x, b.y), a]
    case .circle: return (0...72).map { let w = Double($0) * .pi / 36; return P((a.x + b.x) / 2 + (b.x - a.x) / 2 * cos(w), (a.y + b.y) / 2 + (b.y - a.y) / 2 * sin(w)) }
    }
}
/// True when rule 19 can move the far corner: checked in own tests, not by the model.
func nearlyRound(_ s: InkShape, _ a: CGPoint, _ b: CGPoint) -> Bool {
    let w = abs(b.x - a.x), h = abs(b.y - a.y), q = min(w, h) / max(w, h, 1e-9)
    return s == .box ? q > 0.85 && q < 1 : s == .circle ? q > 0.75 && q < 1 : false
}
/// What is wrong with a clean shape between `a` and `b`, or nil.
func shapeError(_ k: InkStroke, _ s: InkShape, _ a: CGPoint, _ b: CGPoint, tolerance tol: Double = 0.01) -> String? {
    let q = k.points.map(\.at); func near(_ x: CGPoint, _ y: CGPoint, _ t: Double) -> Bool { hypot(x.x - y.x, x.y - y.y) <= t }
    if q.isEmpty { return "no points" }
    if Set(k.points.map(\.pressure)).count != 1 { return "more than one pressure" }
    let length = hypot(b.x - a.x, b.y - a.y)
    if length < 4 { return q.count == 1 ? nil : "\(q.count) points for a movement of \(length)" }
    switch s {
    case .line: return q.count == 2 && near(q[0], a, tol) && near(q[1], b, tol) ? nil : "line \(q), expected \(a) \(b)"
    case .arrow:
        if q.count < 4 || !near(q[0], a, tol) || !near(q[1], b, tol) { return "arrow \(q), expected \(a) \(b)" }
        let head = q.dropFirst(2).map { hypot($0.x - b.x, $0.y - b.y) }.max()!
        if head < 2 || head > max(60, length) { return "head of \(head) on an arrow of \(length)" }
        let sides = q.dropFirst(2).map { ($0.x - b.x) * (b.y - a.y) - ($0.y - b.y) * (b.x - a.x) }
        return sides.contains { $0 > 0.1 } && sides.contains { $0 < -0.1 } ? nil : "the head has one side only: \(q)"
    case .box:
        let c = shapeOutline(.box, a, b)
        if !near(q[0], a, tol) || !near(q[q.count - 1], q[0], tol) { return "box \(q) does not begin and end at \(a)" }
        for k in c where !q.contains(where: { near($0, k, tol) }) { return "box \(q) has no corner \(k)" }
        for i in 1..<q.count where abs(q[i].x - q[i - 1].x) > tol && abs(q[i].y - q[i - 1].y) > tol { return "box \(q) has a side that is not level" }
        for p in q where min(abs(p.x - a.x), abs(p.x - b.x), abs(p.y - a.y), abs(p.y - b.y)) > tol { return "box point \(p) inside" }
        return nil
    case .circle:
        if !near(q[0], q[q.count - 1], tol) { return "circle is not closed" }
        let rx = abs(b.x - a.x) / 2, ry = abs(b.y - a.y) / 2, cx = (a.x + b.x) / 2, cy = (a.y + b.y) / 2
        if q.contains(where: { abs($0.x - cx) > rx + tol || abs($0.y - cy) > ry + tol }) { return "circle outside the rectangle" }
        let xs = q.map(\.x), ys = q.map(\.y)
        if xs.max()! - xs.min()! < 1.95 * rx - tol || ys.max()! - ys.min()! < 1.95 * ry - tol { return "circle does not fill the rectangle" }
        if rx > 1, ry > 1 { for p in q where abs(hypot((p.x - cx) / rx, (p.y - cy) / ry) - 1) > 0.01 + tol / min(rx, ry) { return "point \(p) is not on the ellipse" } }
        return q.count >= 13 ? nil : "circle of \(q.count) points"
    }
}

/// Paths of a hand: points about each 3 to 8 screen points, with a smooth wobble and a small shake.
struct Hand {
    var g: Gen
    init(_ seed: UInt64) { g = Gen(seed: seed) }
    mutating func unit() -> Double { Double(g.int(20001)) / 10000 - 1 }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * (unit() + 1) / 2 }
    /// `wobble` is the largest slow error, in points.
    /// Slow at the corners, as a hand is: small steps there, up to 6 points between them.
    mutating func slowTrace(_ path: [CGPoint], wobble: Double) -> [CGPoint] {
        let f = range(1, 3), ph = unit() * 3; var out = [path[0]], d = 0.0; let total = (1..<path.count).map { hypot(path[$0].x - path[$0 - 1].x, path[$0].y - path[$0 - 1].y) }.reduce(0, +)
        for i in 1..<path.count {
            let a = path[i - 1], b = path[i], l = hypot(b.x - a.x, b.y - a.y), n = max(8, Int(l / 4))
            for j in 1...n { let u = (1 - cos(.pi * Double(j) / Double(n))) / 2, w = 2 * .pi * (d + l * u) / total; out.append(P(a.x + (b.x - a.x) * u + wobble * sin(f * w + ph) + unit() * 0.3, a.y + (b.y - a.y) * u + wobble * cos(f * w + ph) + unit() * 0.3)) }
            d += l
        }
        return out
    }
    mutating func trace(_ path: [CGPoint], wobble: Double) -> [CGPoint] {
        var len = [0.0]; for i in 1..<path.count { len.append(len[i - 1] + hypot(path[i].x - path[i - 1].x, path[i].y - path[i - 1].y)) }
        let total = len[len.count - 1], step = max(3, min(8, total / 60)), n = max(4, Int(total / step))
        let f = [range(1, 3), range(1, 3), range(3, 6), range(3, 6)], ph = [unit() * 3, unit() * 3, unit() * 3, unit() * 3]
        var out: [CGPoint] = [], j = 1
        for i in 0...n {
            let d = total * Double(i) / Double(n); while j < len.count - 1, len[j] < d { j += 1 }
            let u = len[j] == len[j - 1] ? 0 : (d - len[j - 1]) / (len[j] - len[j - 1]), w = 2 * .pi * Double(i) / Double(n)
            out.append(P(path[j - 1].x + (path[j].x - path[j - 1].x) * u + wobble * (0.6 * sin(f[0] * w + ph[0]) + 0.3 * sin(f[2] * w + ph[2])) + unit() * 0.4,
                         path[j - 1].y + (path[j].y - path[j - 1].y) * u + wobble * (0.6 * sin(f[1] * w + ph[1]) + 0.3 * sin(f[3] * w + ph[3])) + unit() * 0.4))
        }
        return out
    }
}
extension InkSheet {
    /// Draws without lifting. The last point repeats, as when the pen holds still.
    mutating func rough(_ pts: [CGPoint]) { begin(at: pts[0], pressure: 0.4, time: 0); for (i, p) in pts.enumerated().dropFirst() { move(to: p, pressure: 0.3 + Double(i % 5) / 10) }; for _ in 0..<3 { move(to: pts[pts.count - 1], pressure: 0.5) } }
}

final class ShapeTests: XCTestCase {
    func testI18_choosing() {
        for tool in [InkCommand.pen, .marker, .fading, .eraser] { for (c, h) in [(InkCommand.line, InkShape.line), (.arrow, .arrow), (.box, .box), (.circle, .circle)] {
            var s = InkSheet(); XCTAssertNil(s.shape); s.perform(tool, time: 0); s.perform(c, time: 0); XCTAssertEqual(s.shape, h)
            XCTAssertEqual(s.tool, tool == .marker ? .marker : tool == .fading ? .fading : .pen)
            for k in [InkCommand.green, .white, .thin, .thick, .thinner, .thicker, .medium, .undo, .redo, .clear] { s.perform(k, time: 0); XCTAssertEqual(s.shape, h, "\(k)") }
            s.perform(.freehand, time: 0); XCTAssertNil(s.shape); for back in [InkCommand.pen, .marker, .fading] { s.perform(c, time: 0); s.perform(back, time: 0); XCTAssertNil(s.shape, "\(back)") }
        } }
        var s = InkSheet(); s.perform(.eraser, time: 0); s.perform(.freehand, time: 0); XCTAssertEqual(s.tool, .pen)
    }
    func testI8_newColorsAndWidths() {
        var s = InkSheet(); let first = s.width
        for (c, k) in [(InkCommand.green, InkColor.green), (.yellow, .yellow), (.black, .black), (.white, .white), (.red, .red), (.blue, .blue)] { s.perform(.eraser, time: 0); s.perform(c, time: 0); XCTAssertEqual(s.color, k); XCTAssertEqual(s.tool, .pen); s.perform(.marker, time: 0); s.perform(c, time: 0); XCTAssertEqual(s.tool, .marker) }
        s.perform(.thin, time: 0); XCTAssertEqual(s.width, InkSheet.widths.lowerBound); s.perform(.extraThick, time: 0); XCTAssertEqual(s.width, InkSheet.widths.upperBound); s.perform(.medium, time: 0); XCTAssertEqual(s.width, first)
        s.perform(.thick, time: 0); XCTAssertTrue(s.width > first && s.width < InkSheet.widths.upperBound); for _ in 0..<20 { s.perform(.thinner, time: 0) }; XCTAssertEqual(s.width, InkSheet.widths.lowerBound)
    }
    func testI19_cleanAllTheTime() {
        let ends = [P(400, 130), P(-300, 200), P(-90, -260), P(210, -80), P(3, 0), P(0, 0), P(60, 12), P(500, 260)]
        for (c, h) in [(InkCommand.line, InkShape.line), (.arrow, .arrow), (.box, .box), (.circle, .circle)] {
            var s = InkSheet(); s.perform(c, time: 0); let a = P(1000, 1000); s.begin(at: a, pressure: 0.4, time: 0)
            for e in ends { let b = P(a.x + e.x, a.y + e.y); s.move(to: b, pressure: 0.9); XCTAssertEqual(s.strokes.count, 1); XCTAssertNil(shapeError(s.strokes[0], h, a, b), "\(c) to \(e)") }
            let old = s.strokes[0].points; s.end(time: 1); XCTAssertEqual(s.strokes[0].points, old); XCTAssertEqual(s.strokes[0].endedAt, 1)
            s.perform(.undo, time: 1); XCTAssertEqual(s.strokes, []); s.perform(.redo, time: 1); XCTAssertEqual(s.strokes.map(\.points), [old]); XCTAssertFalse(s.snap())
        }
    }
    func testI19_circleWithTwoMoves() {
        for e in [P(300, 200), P(-300, 200), P(300, -200), P(-300, -200)] {
            var s = InkSheet(); s.perform(.circle, time: 0); let a = P(1000, 1000), b = P(a.x + e.x, a.y + e.y); s.begin(at: a, pressure: 1, time: 0); s.move(to: b, pressure: 1); XCTAssertNil(shapeError(s.strokes[0], .circle, a, b))
            s.move(to: b, pressure: 1); XCTAssertNil(shapeError(s.strokes[0], .circle, a, b), "the same move again, \(e)")
        }
    }
    func testI19_levelAndUpright() {
        for c in [InkCommand.line, .arrow] { for base in [0.0, 90, 180, 270] { for (off, exact) in [(2.0, true), (-3.4, true), (5, false), (-6, false)] {
            var s = InkSheet(); s.perform(c, time: 0); let w = (base + off) * .pi / 180, a = P(500, 500), b = P(500 + 400 * cos(w), 500 + 400 * sin(w)); s.draw(a, b); let q = s.strokes[0].points[1].at
            if exact { XCTAssertEqual(Int(base) % 180 == 0 ? q.y : q.x, 500, accuracy: 1e-6, "\(c) \(base) \(off)"); assertNear(q, b, 30) } else { assertNear(q, b) }
        } } }
    }
    func testI19_squareAndRound() {
        for (c, limit) in [(InkCommand.box, 0.1), (.circle, 0.2)] { for (sx, sy) in [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1)] { for tall in [false, true] { for part in [0.3, 0.8, 1.35] {
            let long = 300.0, short = long * (1 - limit * part), w = tall ? short : long, h = tall ? long : short, a = P(1000, 1000)
            var s = InkSheet(); s.perform(c, time: 0); s.draw(a, P(a.x + sx * w, a.y + sy * h)); let q = s.strokes[0].points.map(\.at), xs = q.map(\.x), ys = q.map(\.y)
            let gw = xs.max()! - xs.min()!, gh = ys.max()! - ys.min()!
            if part < 1 { XCTAssertEqual(gw, gh, accuracy: 0.02 * long, "\(c) \(w) x \(h)"); XCTAssertEqual(gw, long, accuracy: limit * long + 1) } else { XCTAssertEqual(gw, w, accuracy: 0.02 * w); XCTAssertEqual(gh, h, accuracy: 0.02 * h) }
            XCTAssertEqual(sx > 0 ? xs.min()! : xs.max()!, 1000, accuracy: 3, "the first corner stays"); XCTAssertEqual(sy > 0 ? ys.min()! : ys.max()!, 1000, accuracy: 3)
        } } } }
    }

    // MARK: Hold to snap

    enum Kind: String { case line, arrow, box, circle }
    static func path(_ kind: Kind, _ h: inout Hand) -> (pts: [CGPoint], box: CGRect, a: CGPoint, b: CGPoint) {
        let size = [60, 90, 140, 250, 450, 800][h.g.int(6)] * h.range(0.9, 1.1), c = P(1500 + h.unit() * 200, 1500 + h.unit() * 200)
        switch kind {
        case .line, .arrow:
            let w = h.unit() * .pi, a = P(c.x - size / 2 * cos(w), c.y - size / 2 * sin(w)), b = P(c.x + size / 2 * cos(w), c.y + size / 2 * sin(w))
            if kind == .line { return (h.trace([a, b], wobble: size * 0.012), .null, a, b) }
            let r = max(14, min(60, size * h.range(0.18, 0.28))), k = h.range(28, 42) * .pi / 180, side = h.g.int(2) == 0 ? 1.0 : -1
            func barb(_ s: Double) -> CGPoint { P(b.x - r * cos(w + s * k), b.y - r * sin(w + s * k)) }
            return (h.slowTrace([a, b, barb(side), b, barb(-side)], wobble: min(size * 0.01, r * 0.05)), .null, a, b)
        case .box, .circle:
            let q = h.range(0.4, 1), wide = h.g.int(2) == 0, w = wide ? size : size * q, t = wide ? size * q : size, box = CGRect(x: c.x - w / 2, y: c.y - t / 2, width: w, height: t), turn = h.g.int(2) == 0 ? 1.0 : -1
            var pts: [CGPoint] = []
            if kind == .circle {
                let from = h.unit() * .pi, gap = h.range(-0.12, 0.12); for i in 0...60 { let v = from + turn * (2 * .pi + gap) * Double(i) / 60; pts.append(P(c.x + w / 2 * cos(v), c.y + t / 2 * sin(v))) }
            } else {
                let k = [P(box.minX, box.minY), P(box.maxX, box.minY), P(box.maxX, box.maxY), P(box.minX, box.maxY)], s = h.g.int(4), u = h.g.int(2) == 0 ? 0 : h.range(0.2, 0.8), d = turn > 0 ? 1 : 3
                let first = P(k[s].x + (k[(s + d) % 4].x - k[s].x) * u, k[s].y + (k[(s + d) % 4].y - k[s].y) * u)
                pts = [first] + (1...4).map { k[(s + d * $0) % 4] } + (u > 0 ? [first] : [])
            }
            return (h.trace(pts, wobble: size * q * 0.012), box, c, c)
        }
    }
    static func kind(of q: [CGPoint]) -> Kind? {
        if q.count == 2 { return .line }
        guard q.count >= 4 else { return nil }
        if hypot(q[0].x - q[q.count - 1].x, q[0].y - q[q.count - 1].y) > 0.01 { return .arrow }
        return q.count >= 13 ? .circle : .box
    }
    func testI20_roughShapesSnap() {
        for kind in [Kind.line, .arrow, .box, .circle] {
            var missed: [String] = [], wrong: [String] = []
            for seed in 1...1500 as ClosedRange<UInt64> {
                var h = Hand(seed); let p = Self.path(kind, &h), xs = p.pts.map(\.x), ys = p.pts.map(\.y), size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
                var s = InkSheet(); s.rough(p.pts); let about = "seed \(seed) size \(Int(size))\(p.box.isNull ? " angle \(Int(atan2(p.b.y - p.a.y, p.b.x - p.a.x) * 180 / .pi))" : " \(Int(p.box.width))x\(Int(p.box.height))")"
                guard s.snap() else { missed.append(about); continue }
                let k = s.strokes[0], q = k.points.map(\.at); XCTAssertFalse(s.snap(), "a second time")
                let tol = size * 0.12 + 4
                var ok = Self.kind(of: q) == kind && Set(k.points.map(\.pressure)).count == 1
                switch kind {
                case .line, .arrow: ok = ok && hypot(q[0].x - p.a.x, q[0].y - p.a.y) < tol && hypot(q[1].x - p.b.x, q[1].y - p.b.y) < tol
                case .box, .circle: ok = ok && abs(q.map(\.x).min()! - p.box.minX) < tol && abs(q.map(\.x).max()! - p.box.maxX) < tol && abs(q.map(\.y).min()! - p.box.minY) < tol && abs(q.map(\.y).max()! - p.box.maxY) < tol
                }
                if !ok { wrong.append("\(about) became \(Self.kind(of: q)?.rawValue ?? "?") \(q.prefix(5))") }
            }
            print("snap \(kind): missed \(missed.count), wrong \(wrong.count) of 1500")
            XCTAssertEqual(wrong.count, 0, "\(kind): \(wrong.prefix(5))"); XCTAssertLessThanOrEqual(missed.count, 15, "\(kind) missed more than 1%: \(missed.count), \(missed.prefix(8))")
        }
    }
    /// Exact arrows, without any shake: shaft, one side of the head, back to the tip, other side.
    func testI20_exactArrowsSnap() {
        var missed: [String: Int] = [:]
        for len in [80.0, 150, 300, 600] { for part in [0.12, 0.18, 0.24, 0.3] { for k in [28.0, 35, 42] { for angle in stride(from: 0.0, to: 360, by: 30) {
            let w = angle * .pi / 180, d = k * .pi / 180, r = max(14, min(len * part, 90)), a = P(1000, 1000), b = P(1000 + len * cos(w), 1000 + len * sin(w)); var pts = [a]
            for (p, q) in [(a, b), (b, P(b.x - r * cos(w + d), b.y - r * sin(w + d))), (P(b.x - r * cos(w + d), b.y - r * sin(w + d)), b), (b, P(b.x - r * cos(w - d), b.y - r * sin(w - d)))] {
                let n = max(8, Int(hypot(q.x - p.x, q.y - p.y) / 4)); for j in 1...n { let u = (1 - cos(.pi * Double(j) / Double(n))) / 2; pts.append(P(p.x + (q.x - p.x) * u, p.y + (q.y - p.y) * u)) }
            }
            var s = InkSheet(); s.rough(pts); if s.snap() { XCTAssertEqual(Self.kind(of: s.strokes[0].points.map(\.at)), .arrow) } else { missed["shaft \(Int(len)) head \(Int(r))", default: 0] += 1 }
        } } } }
        XCTAssertEqual(missed, [:], "of 36 each")
    }
    static func others() -> [(String, [CGPoint])] {
        func f(_ n: Int, _ g: (Double) -> (Double, Double)) -> [CGPoint] { (0...n).map { let p = g(Double($0) / Double(n)); return P(p.0, p.1) } }
        let pi = Double.pi
        func arc(_ from: Double, _ to: Double, _ rx: Double = 0.5, _ ry: Double = 0.5) -> [CGPoint] { f(60) { let v = (from + (to - from) * $0) * pi / 180; return (rx * cos(v), ry * sin(v)) } }
        func tilt(_ p: [CGPoint], _ d: Double) -> [CGPoint] { let w = d * pi / 180; return p.map { P($0.x * cos(w) - $0.y * sin(w), $0.x * sin(w) + $0.y * cos(w)) } }
        return [
            ("S", f(80) { (0.3 * sin(2 * pi * $0), $0) }), ("U", [P(0, 0)] + arc(180, 0, 0.35, 0.35).map { P($0.x + 0.35, $0.y + 0.65) } + [P(0.7, 0)]), ("C", arc(-50, -310)), ("half circle", arc(180, 360)),
            ("spiral", f(200) { let r = 0.1 + 0.4 * $0; return (r * cos(6 * pi * $0), r * sin(6 * pi * $0)) }), ("spiral inwards", f(200) { let r = 0.5 - 0.4 * $0; return (r * cos(5 * pi * $0), r * sin(5 * pi * $0)) }),
            ("zigzag", (0...6).map { P(Double($0) / 6, $0 % 2 == 0 ? 0 : 0.3) }), ("low zigzag", (0...10).map { P(Double($0) / 10, $0 % 2 == 0 ? 0 : 0.12) }), ("tick mark", [P(0, 0.5), P(0.3, 0.8), P(1, 0)]), ("steep tick mark", [P(0, 0.6), P(0.2, 0.9), P(0.6, 0)]),
            ("triangle", [P(0.5, 0), P(1, 0.87), P(0, 0.87), P(0.5, 0)]), ("right triangle", [P(0, 0), P(0, 1), P(1, 1), P(0, 0)]), ("V", [P(0, 0), P(0.4, 1), P(0.8, 0)]), ("L", [P(0, 0), P(0, 1), P(0.6, 1)]), ("7", [P(0, 0), P(0.6, 0), P(0.2, 1)]), ("Z", [P(0, 0), P(0.8, 0), P(0, 1), P(0.8, 1)]),
            ("M", [P(0, 1), P(0.1, 0), P(0.4, 0.7), P(0.7, 0), P(0.8, 1)]), ("W", [P(0, 0), P(0.2, 1), P(0.4, 0.3), P(0.6, 1), P(0.8, 0)]), ("figure 8", f(120) { (0.3 * sin(4 * pi * $0), 0.5 * cos(2 * pi * $0)) }),
            ("star", (0...5).map { let v = (Double($0) * 144 - 90) * pi / 180; return P(0.5 * cos(v), 0.5 * sin(v)) }), ("diamond", [P(0.5, 0), P(1, 0.5), P(0.5, 1), P(0, 0.5), P(0.5, 0)]),
            ("tilted box", tilt([P(0, 0), P(1, 0), P(1, 0.6), P(0, 0.6), P(0, 0)], 30)), ("tilted ellipse", tilt(arc(0, 360, 0.5, 0.2), 45)), ("three sides of a box", [P(0, 0), P(1, 0), P(1, 0.7), P(0, 0.7)]),
            ("wave", f(120) { ($0, 0.1 * sin(6 * pi * $0)) }), ("bow", f(60) { ($0, 0.25 * sin(pi * $0)) }), ("word (loops)", f(300) { ($0 + 0.05 * cos(16 * pi * $0), 0.12 * sin(16 * pi * $0)) }), ("word (mixed)", f(400) { ($0 + 0.04 * sin(22 * pi * $0), 0.1 * sin(14 * pi * $0) + 0.05 * sin(31 * pi * $0)) }),
            ("e", f(100) { let v = (-10 - 300 * $0) * pi / 180; return $0 < 0.2 ? (-0.5 + 5 * $0, 0) : (0.5 * cos(v + 0.9), 0.5 * sin(v + 0.9)) }), ("plus in one stroke", [P(0.5, 0), P(0.5, 1), P(0, 0.5), P(1, 0.5)]), ("line and back", [P(0, 0), P(1, 0.1), P(0.3, 0.2)]), ("circle twice", arc(0, 720).map { $0 } ),
        ]
    }
    func testI21_otherStrokesStay() {
        var bad: [String: Int] = [:], example: [String: String] = [:], n = 0
        for (name, path) in Self.others() where name != "circle twice" { for size in [50.0, 90, 160, 300, 600] { for seed in 1...12 as ClosedRange<UInt64> {
            var h = Hand(seed); let flip = seed % 3 == 0 && !name.hasSuffix("tick mark") ? path.reversed().map { $0 } : path
            let pts = h.trace(flip.map { P(1000 + $0.x * size, 1000 + $0.y * size) }, wobble: size * 0.01)
            var s = InkSheet(); s.rough(pts); let old = s.strokes; n += 1
            if s.snap() { bad[name, default: 0] += 1; example[name] = "size \(size) seed \(seed) became \(Self.kind(of: s.strokes[0].points.map(\.at))?.rawValue ?? "?")" } else { XCTAssertEqual(s.strokes, old) }
        } } }
        print("strokes that must stay: \(n), snapped \(bad)"); XCTAssertEqual(bad, [:], "\(example)")
    }
    func testI21_smallStrokesStay() {
        for kind in [Kind.line, .box, .circle, .arrow] { for size in [6.0, 12, 18] {
            for w in [0.0, 40, 90, 200] {
                let v = w * .pi / 180, a = P(500, 500)
                let line = [a, P(500 + size * cos(v), 500 + size * sin(v))]
                let pts = kind == .line ? line : kind == .arrow ? line + [P(line[1].x - size * 0.3, line[1].y - size * 0.2), line[1], P(line[1].x - size * 0.3, line[1].y + size * 0.2)] : shapeOutline(kind == .box ? .box : .circle, a, P(500 + size, 500 + size * 0.8))
                var h = Hand(3), s = InkSheet(); s.rough(h.trace(pts, wobble: 0.3)); let old = s.strokes
                XCTAssertFalse(s.snap(), "\(kind) of \(size) points"); XCTAssertEqual(s.strokes, old)
            }
        } }
    }
    func testI21_snapWithNothingToDo() {
        var s = InkSheet(); XCTAssertFalse(s.snap()); s.draw(P(0, 0), P(100, 0), P(200, 1)); let old = s.strokes; XCTAssertFalse(s.snap(), "the stroke has ended"); XCTAssertEqual(s.strokes, old)
        s.perform(.eraser, time: 0); s.begin(at: P(0, 500), pressure: 1, time: 0); for i in 1...20 { s.move(to: P(Double(i) * 20, 500), pressure: 1) }; XCTAssertFalse(s.snap()); s.end(time: 0); XCTAssertEqual(s.strokes, old)
        for c in [InkCommand.line, .arrow, .box, .circle] { s.perform(c, time: 0); s.begin(at: P(0, 0), pressure: 1, time: 0); s.move(to: P(300, 200), pressure: 1); let k = s.strokes; XCTAssertFalse(s.snap()); XCTAssertEqual(s.strokes, k); s.end(time: 0) }
        s = InkSheet(); s.begin(at: P(5, 5), pressure: 1, time: 0); XCTAssertFalse(s.snap()); XCTAssertEqual(s.strokes[0].points.count, 1)
    }
    func testI20_afterTheSnapNothingChanges() {
        for tool in [InkCommand.pen, .marker, .fading] {
            var s = InkSheet(); s.perform(tool, time: 0); var h = Hand(5); s.rough(h.trace([P(0, 0), P(300, 200)], wobble: 2)); XCTAssertTrue(s.snap(), "\(tool)"); let q = s.strokes[0].points
            s.move(to: P(900, 900), pressure: 1); XCTAssertEqual(s.strokes[0].points, q); XCTAssertNil(s.strokes[0].endedAt); s.end(time: 1); XCTAssertEqual(s.strokes[0].points, q); XCTAssertEqual(s.strokes[0].endedAt, 1); XCTAssertNil(s.shape, "still freehand")
            if tool != .fading { s.perform(.undo, time: 1); XCTAssertEqual(s.strokes, []); s.perform(.redo, time: 1); XCTAssertEqual(s.strokes.map(\.points), [q]) }
            s.begin(at: P(0, 0), pressure: 1, time: 2); s.move(to: P(50, 0), pressure: 1); s.move(to: P(50, 50), pressure: 1); XCTAssertEqual(s.strokes.last?.points.count, 3, "the next stroke is freehand")
        }
    }

    // MARK: Engine. One tablet step is one screen point.

    private func big(_ change: (inout Settings) -> Void = { _ in }) -> Rig {
        let r = Rig(screen: CGRect(x: 0, y: 0, width: 4096, height: 4096), tablet: [0: D], change: change); r.report(1000, 1000); r.press(0); r.quiet(0.05); r.clear(); return r
    }
    private func drawRough(_ r: Rig, _ pts: [CGPoint]) { r.report(Int(pts[0].x), Int(pts[0].y), raw: hover); r.touch(); for p in pts.dropFirst() { r.report(Int(p.x), Int(p.y)) } }
    func testI20_holdTime() {
        for sm in [0, 0.15, 1.0] {
            var h = Hand(9); let r = big { $0.smoothing = sm; $0.tapSteadiness = 2 }; drawRough(r, h.trace([P(1000, 1000), P(1500, 1300)], wobble: 3)); let n = r.strokes[0].points.count
            for i in 0..<70 { r.report(1500 + i % 3, 1300 - i % 2) }; XCTAssertGreaterThanOrEqual(r.strokes[0].points.count, n, "0.42 s: not yet")
            for i in 0..<25 { r.report(1500 + i % 3, 1300 - i % 2) }; XCTAssertEqual(r.strokes[0].points.count, 2, "0.57 s, smoothing \(sm)"); let q = r.strokes[0].points; assertNear(q[0].at, P(1000, 1000), 8); assertNear(q[1].at, P(1500, 1300), 12)
            r.glide(to: 2500, 2500); XCTAssertEqual(r.strokes[0].points, q); r.lift(); XCTAssertEqual(r.strokes[0].points, q); XCTAssertNotNil(r.strokes[0].endedAt); r.assertQuiet()
            r.press(slot(.ink(.undo))); XCTAssertEqual(r.strokes, []); r.press(slot(.ink(.redo))); XCTAssertEqual(r.strokes.map(\.points), [q])
        }
    }
    func testI20_withoutTheHoldNothingChanges() {
        for (c, p) in [(0, [P(1000, 1000), P(1500, 1300)]), (1, [P(1000, 1000), P(1400, 1000), P(1400, 1300), P(1000, 1300), P(1000, 1000)])] {
            var h = Hand(UInt64(c + 2)); let r = big(), pts = h.trace(p, wobble: 2); drawRough(r, pts); r.stay(0.3); r.lift(); r.stay(1); XCTAssertGreaterThan(r.strokes[0].points.count, 20)
            for i in 0..<100 { r.report(2000 + i * 6, 2000, raw: tip) }; XCTAssertGreaterThan(r.strokes[1].points.count, 20, "slow, but it never stops"); r.lift()
        }
    }
    func testI20_theTimeStartsAgainAfterAMovement() {
        var h = Hand(4); let r = big(); drawRough(r, h.trace([P(1000, 1000), P(1500, 1000)], wobble: 1)); r.stay(0.4); r.report(1512, 1000); r.stay(0.4); XCTAssertGreaterThan(r.strokes[0].points.count, 20); r.stay(0.2); XCTAssertEqual(r.strokes[0].points.count, 2); r.lift()
    }
    func testI20_eachShapeAndTool() {
        for tool in [InkCommand.pen, .marker, .fading] { for (n, kind) in [Kind.line, .arrow, .box, .circle].enumerated() {
            var h = Hand(UInt64(20 + n)); var p = Self.path(kind, &h); if p.pts.count < 25 { h = Hand(77); p = Self.path(kind, &h) }
            let r = big(); r.press(slot(.ink(tool))); drawRough(r, p.pts); r.stay(0.6); XCTAssertEqual(Self.kind(of: r.strokes[0].points.map(\.at)), kind, "\(tool)"); r.report(3000, 3000); r.lift(); XCTAssertEqual(r.strokes.count, 1); r.assertQuiet()
        } }
    }
    func testI20_eraserAndAppStrokesAreNotTouched() {
        let r = big(); r.press(slot(.ink(.eraser))); r.touch(); r.glide(to: 1500, 1500); r.stay(1); r.lift(); XCTAssertEqual(r.strokes, [])
        let a = Rig(); a.report(); a.touch(); a.glide(to: 2500, 2300); let n = a.draws.count; a.stay(1); for e in a.draws.dropFirst(n) { assertNear(e.point, a.here) }; a.lift(); a.check()
    }
}
