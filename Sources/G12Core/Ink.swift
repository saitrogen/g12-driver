import CoreGraphics

public enum InkCommand: String, Codable, CaseIterable, Hashable {
    case undo, redo, pen, eraser, marker, fading, red, blue, thinner, thicker, clear
}
public enum InkTool { case pen, marker, fading, eraser }
public enum InkColor { case red, blue }

public struct InkPoint: Equatable {
    public var at: CGPoint, pressure: Double
    public init(at: CGPoint, pressure: Double) { self.at = at; self.pressure = pressure }
}

public struct InkStroke: Equatable {
    let id: Int
    public let tool: InkTool, color: InkColor, width: Double
    public var points: [InkPoint]
    /// nil = still being drawn.
    public var endedAt: Double?
}

/// The clear sheet above all apps. Rules: docs/ink.md.
public struct InkSheet {
    public static let widths = 1.0...12.0, fadeTime = 1.5
    private static let steps = [1.0, 2, 3, 4.5, 6, 8, 10, 12], eraserRadius = 10.0

    public private(set) var strokes: [InkStroke] = []
    public private(set) var tool = InkTool.pen, color = InkColor.red
    public var width: Double { Self.steps[step] }
    private var step = 2, nextID = 0
    /// Lasting strokes before each step, and the ones that undo took back.
    private var undone: [[InkStroke]] = [], done: [[InkStroke]] = []
    private var erasing: (from: CGPoint, before: [InkStroke])?

    public init() {}

    private var lasting: [InkStroke] { strokes.filter { $0.tool != .fading } }
    private var isOpen: Bool { strokes.last.map { $0.endedAt == nil } ?? false }

    public mutating func begin(at p: CGPoint, pressure: Double, time: Double) {
        end(time: time)
        if tool == .eraser { erasing = (p, lasting); erase(from: p, to: p); return }
        nextID += 1
        strokes.append(InkStroke(id: nextID, tool: tool, color: color, width: width, points: [InkPoint(at: p, pressure: pressure)]))
    }

    public mutating func move(to p: CGPoint, pressure: Double) {
        if let e = erasing { erase(from: e.from, to: p); erasing?.from = p }
        else if isOpen { strokes[strokes.count - 1].points.append(InkPoint(at: p, pressure: pressure)) }
    }

    public mutating func end(time: Double) {
        if let e = erasing {
            erasing = nil
            if lasting != e.before { remember(e.before) }
        } else if isOpen {
            let before = lasting.filter { $0.endedAt != nil }
            strokes[strokes.count - 1].endedAt = time
            if strokes[strokes.count - 1].tool != .fading { remember(before) }
        }
    }

    public mutating func perform(_ c: InkCommand, time: Double) {
        end(time: time)
        switch c {
        case .undo: if let s = done.popLast() { undone.append(lasting); replace(s) }
        case .redo: if let s = undone.popLast() { done.append(lasting); replace(s) }
        case .clear:
            let before = lasting
            strokes = []
            if !before.isEmpty { remember(before) }
        case .pen: tool = .pen
        case .marker: tool = .marker
        case .fading: tool = .fading
        case .eraser: tool = .eraser
        case .red, .blue:
            color = c == .red ? .red : .blue
            if tool == .eraser { tool = .pen }
        case .thinner: step = max(step - 1, 0)
        case .thicker: step = min(step + 1, Self.steps.count - 1)
        }
    }

    public mutating func tick(time: Double) {
        strokes = strokes.filter { opacity(of: $0, time: time) > 0 }
    }

    public func opacity(of s: InkStroke, time: Double) -> Double {
        guard s.tool == .fading, let e = s.endedAt else { return 1 }
        return min(max(1 - (time - e) / Self.fadeTime, 0), 1)
    }
    /// Something on the sheet is fading, so it must be drawn again.
    public var isFading: Bool { strokes.contains { $0.tool == .fading && $0.endedAt != nil } }

    private mutating func remember(_ before: [InkStroke]) { done.append(before); undone = [] }
    private mutating func replace(_ s: [InkStroke]) { strokes = (s + strokes.filter { $0.tool == .fading }).sorted { $0.id < $1.id } }

    // MARK: Eraser

    private mutating func erase(from a: CGPoint, to b: CGPoint) {
        strokes.removeAll { s in
            let reach = Self.eraserRadius + s.width / 2
            if s.points.count == 1 { return Self.distance(a, b, s.points[0].at, s.points[0].at) <= reach }
            return zip(s.points, s.points.dropFirst()).contains { Self.distance(a, b, $0.at, $1.at) <= reach }
        }
    }

    /// Shortest distance between the lines a-b and c-d.
    static func distance(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Double {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> Double { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        if side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0 { return 0 }
        func reach(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> Double {
            let dx = q.x - p.x, dy = q.y - p.y, l = dx * dx + dy * dy
            let t = l == 0 ? 0 : min(max(((r.x - p.x) * dx + (r.y - p.y) * dy) / l, 0), 1)
            return hypot(r.x - p.x - t * dx, r.y - p.y - t * dy)
        }
        return min(reach(a, b, c), reach(a, b, d), reach(c, d, a), reach(c, d, b))
    }
}

/// Takes the pen events while drawing. The app below gets only the cursor movement.
final class InkRouter: EventSink {
    unowned let app: EventSink
    var sheet = InkSheet(), time = 0.0
    var changed: () -> Void = {}
    private var lastPoint = CGPoint.zero
    init(app: EventSink) { self.app = app }

    func proximity(entering: Bool, at p: CGPoint) { app.proximity(entering: entering, at: p) }
    func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) {
        app.move(to: p, held: nil, pressure: 0, clicks: 0)
        if held == .left { sheet.move(to: p, pressure: pressure); lastPoint = p; changed() }
    }
    func button(_ b: MouseButton, down: Bool, at p: CGPoint, pressure: Double, clicks: Int) {
        guard b == .left else { return }
        if down { sheet.begin(at: p, pressure: pressure, time: time) } else {
            if p != lastPoint { sheet.move(to: p, pressure: sheet.strokes.last?.points.last?.pressure ?? 0) }
            sheet.end(time: time)
        }
        lastPoint = p; changed()
    }
    func key(code: UInt16, flags: UInt64, down: Bool) {}
    func scroll(lines: Int) {}
    func pan(dx: Double, dy: Double) {}
    func nextScreen() { app.nextScreen() }
}
