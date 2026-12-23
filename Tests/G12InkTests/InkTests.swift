import XCTest
import G12Core

// Tests for rules 1-9 of docs/ink.md (the sheet).

func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

extension InkSheet {
    /// A complete movement with the tool that is chosen.
    mutating func draw(_ pts: CGPoint..., at t: Double = 0) {
        begin(at: pts[0], pressure: 0.5, time: t); for p in pts.dropFirst() { move(to: p, pressure: 0.5) }; end(time: t)
    }
    mutating func erase(_ pts: CGPoint..., at t: Double = 0) {
        let old = tool; perform(.eraser, time: t)
        begin(at: pts[0], pressure: 0.5, time: t); for p in pts.dropFirst() { move(to: p, pressure: 0.5) }; end(time: t)
        perform(old == .marker ? .marker : old == .fading ? .fading : .pen, time: t)
    }
    var starts: [CGPoint] { strokes.map { $0.points[0].at } }
}

final class SheetTests: XCTestCase {
    func testI1_newSheet() {
        let s = InkSheet()
        XCTAssertEqual(s.strokes, []); XCTAssertEqual(s.tool, .pen); XCTAssertEqual(s.color, .red); XCTAssertTrue(InkSheet.widths.contains(s.width))
    }

    func testI2_strokeKeepsItsLook() {
        var s = InkSheet(); let w = s.width
        s.begin(at: P(1, 2), pressure: 0.1, time: 3); XCTAssertEqual(s.strokes.count, 1); XCTAssertNil(s.strokes[0].endedAt)
        s.move(to: P(3, 4), pressure: 0.9); s.end(time: 5)
        for c in [InkCommand.thicker, .blue, .marker, .thinner, .thinner, .red, .eraser, .fading] { s.perform(c, time: 6) }
        XCTAssertEqual(s.strokes.count, 1); let k = s.strokes[0]
        XCTAssertEqual(k.points, [InkPoint(at: P(1, 2), pressure: 0.1), InkPoint(at: P(3, 4), pressure: 0.9)])
        XCTAssertEqual(k.tool, .pen); XCTAssertEqual(k.color, .red); XCTAssertEqual(k.width, w); XCTAssertEqual(k.endedAt, 5)
    }
    func testI2_tapIsOnePoint() {
        for c in [InkCommand.pen, .marker, .fading] {
            var s = InkSheet(); s.perform(c, time: 0); s.draw(P(9, 9))
            XCTAssertEqual(s.strokes.map(\.points), [[InkPoint(at: P(9, 9), pressure: 0.5)]])
        }
    }
    func testI3_withoutBegin() {
        for c in [InkCommand.pen, .fading, .eraser] {
            var s = InkSheet(); s.draw(P(0, 0), P(50, 0)); s.perform(c, time: 0); let old = s.strokes
            s.move(to: P(20, 0), pressure: 1); s.end(time: 1); s.move(to: P(20, 0), pressure: 1)
            XCTAssertEqual(s.strokes, old); s.perform(.undo, time: 2); XCTAssertEqual(s.strokes, [], "no extra step")
        }
    }
    func testI3_secondBeginEndsTheFirst() {
        var s = InkSheet()
        s.begin(at: P(0, 0), pressure: 1, time: 1); s.move(to: P(5, 0), pressure: 1); s.begin(at: P(90, 0), pressure: 1, time: 2); s.move(to: P(95, 0), pressure: 1)
        XCTAssertEqual(s.strokes.map(\.points.count), [2, 2]); XCTAssertEqual(s.strokes[0].endedAt, 2); XCTAssertNil(s.strokes[1].endedAt)
        s.end(time: 3); s.perform(.undo, time: 4); XCTAssertEqual(s.starts, [P(0, 0)]); s.perform(.undo, time: 4); XCTAssertEqual(s.strokes, [])
    }
    func testI3_secondBeginEndsTheEraserStep() {
        var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(200, 0)); s.perform(.eraser, time: 0)
        s.begin(at: P(0, 0), pressure: 1, time: 1); s.begin(at: P(200, 0), pressure: 1, time: 2); s.end(time: 3)
        XCTAssertEqual(s.strokes, []); s.perform(.undo, time: 4); XCTAssertEqual(s.starts, [P(200, 0)]); s.perform(.undo, time: 4); XCTAssertEqual(s.starts, [P(0, 0), P(200, 0)])
    }

    func testI4_hits() {
        let cases: [(String, [CGPoint], [CGPoint])] = [
            ("point on a point", [P(0, 0)], [P(0, 0)]),
            ("point in the middle of a long line", [P(0, 0), P(1000, 600)], [P(500, 300)]),
            ("fast across", [P(0, 0), P(1000, 0)], [P(500, -900), P(500, 900)]),
            ("fast diagonal across", [P(0, 0), P(1000, 1000)], [P(1000, 0), P(0, 1000)]),
            ("fast over a tap", [P(300, 300)], [P(0, 0), P(900, 900)]),
            ("the second part of the movement", [P(500, 0), P(500, 100)], [P(0, 500), P(0, 50), P(900, 50)]),
            ("ends on the line", [P(0, 0), P(1000, 0)], [P(400, 800), P(400, 0)]),
            ("starts on the line", [P(0, 0), P(1000, 0)], [P(400, 0), P(400, 800)]),
            ("along the line", [P(0, 0), P(100, 0)], [P(-500, 0), P(700, 0)]),
            ("inside the line", [P(0, 0), P(1000, 0)], [P(400, 0), P(420, 0)]),
            ("third part of the stroke", [P(0, 0), P(200, 0), P(200, 400), P(600, 400)], [P(400, 300), P(400, 900)]),
            ("same place twice", [P(0, 0), P(100, 0)], [P(50, 300), P(50, 300), P(50, -300)]),
            ("stroke that has equal points", [P(0, 0), P(0, 0), P(800, 0)], [P(400, -300), P(400, 300)]),
            ("negative side", [P(-900, -900), P(-100, -900)], [P(-500, -1000), P(-500, -800)]),
        ]
        for (name, line, path) in cases { for tool in [InkCommand.pen, .marker, .fading] {
            var s = InkSheet(); s.perform(tool, time: 0); s.begin(at: line[0], pressure: 1, time: 0); for p in line.dropFirst() { s.move(to: p, pressure: 0.1) }; s.end(time: 0)
            s.perform(.eraser, time: 0); s.begin(at: path[0], pressure: 1, time: 0); for p in path.dropFirst() { s.move(to: p, pressure: 1) }
            s.end(time: 0); XCTAssertEqual(s.strokes, [], "\(name), \(tool)")
        } }
    }
    func testI4_misses() {
        let cases: [(String, [CGPoint], [CGPoint])] = [
            ("past the end", [P(0, 0), P(100, 0)], [P(200, -500), P(200, 500)]),
            ("beside", [P(0, 0), P(1000, 0)], [P(0, 60), P(1000, 60)]),
            ("in the box of a diagonal", [P(0, 0), P(1000, 1000)], [P(900, 100), P(600, 100)]),
            ("stops before", [P(0, 0), P(1000, 0)], [P(500, 900), P(500, 60)]),
            ("inside a U", [P(0, 0), P(0, 500), P(500, 500), P(500, 0)], [P(250, 0), P(250, 400)]),
        ]
        for (name, line, path) in cases {
            var s = InkSheet(); s.begin(at: line[0], pressure: 1, time: 0); for p in line.dropFirst() { s.move(to: p, pressure: 1) }; s.end(time: 0)
            s.perform(.eraser, time: 0); s.begin(at: path[0], pressure: 1, time: 0); for p in path.dropFirst() { s.move(to: p, pressure: 1) }; s.end(time: 0)
            XCTAssertEqual(s.strokes.count, 1, name); s.perform(.undo, time: 0); XCTAssertEqual(s.strokes, [], "\(name): a miss is no step")
        }
    }
    func testI4_twoMovementsAreNotJoined() {
        var s = InkSheet(); s.draw(P(500, -100), P(500, 100)); s.erase(P(0, 0)); s.erase(P(1000, 0)); XCTAssertEqual(s.strokes.count, 1)
        s.perform(.eraser, time: 0); s.begin(at: P(0, 0), pressure: 1, time: 0); s.begin(at: P(1000, 0), pressure: 1, time: 0); s.end(time: 0); XCTAssertEqual(s.strokes.count, 1)
    }
    func testI4_oneMovementIsOneStepAndOrderComesBack() {
        var s = InkSheet()
        for i in 0..<5 { s.draw(P(Double(i) * 100, 0), P(Double(i) * 100, 100)) }
        let old = s.strokes
        s.perform(.eraser, time: 0); s.begin(at: P(100, 50), pressure: 1, time: 0); XCTAssertFalse(s.strokes.contains { $0.tool == .eraser })
        s.move(to: P(130, 300), pressure: 1); s.move(to: P(300, 300), pressure: 1); s.move(to: P(300, 50), pressure: 1); s.end(time: 0)
        XCTAssertEqual(s.starts, [P(0, 0), P(200, 0), P(400, 0)])
        s.perform(.undo, time: 1); XCTAssertEqual(s.strokes, old); s.perform(.redo, time: 1); XCTAssertEqual(s.starts, [P(0, 0), P(200, 0), P(400, 0)])
    }
    func testI4_aMissKeepsTheRedoList() {
        var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); s.perform(.undo, time: 0); s.erase(P(700, 700)); s.perform(.redo, time: 0); XCTAssertEqual(s.strokes.count, 2)
    }

    func testI5_undoRedoAll() {
        var s = InkSheet(), states = [s.strokes]
        func add(_ f: () -> Void) { f(); states.append(s.strokes) }
        add { s.draw(P(0, 0), P(0, 100)) }; add { s.perform(.blue, time: 0); s.draw(P(100, 0), P(100, 100)) }; add { s.erase(P(-50, 50), P(150, 50)) }
        add { s.perform(.marker, time: 0); s.draw(P(200, 0)) }; add { s.draw(P(300, 0)) }; add { s.perform(.clear, time: 0) }; add { s.draw(P(400, 0)) }
        for _ in 0..<2 {
            for i in states.indices.reversed().dropFirst() { s.perform(.undo, time: 1); XCTAssertEqual(s.strokes, states[i]) }
            s.perform(.undo, time: 1); s.perform(.undo, time: 1); XCTAssertEqual(s.strokes, [])
            for i in states.indices.dropFirst() { s.perform(.redo, time: 1); XCTAssertEqual(s.strokes, states[i]) }
            s.perform(.redo, time: 1); XCTAssertEqual(s.strokes, states.last)
        }
    }
    func testI5_eachNewStepEmptiesRedo() {
        let steps: [(inout InkSheet) -> Void] = [{ $0.draw(P(500, 500)) }, { $0.erase(P(0, 0)) }, { $0.perform(.clear, time: 0) }]
        for f in steps {
            var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); s.perform(.undo, time: 0); f(&s)
            let old = s.strokes; s.perform(.redo, time: 0); XCTAssertEqual(s.strokes, old)
        }
    }
    func testI5_otherCommandsKeepRedo() {
        for c in InkCommand.allCases where ![.undo, .redo, .clear].contains(c) {
            var s = InkSheet(); s.draw(P(0, 0)); s.perform(.undo, time: 0); s.perform(c, time: 0); s.perform(.redo, time: 0); XCTAssertEqual(s.strokes.count, 1, "\(c)")
        }
    }

    func testI6_clear() {
        var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); let old = s.strokes; s.perform(.clear, time: 0); XCTAssertEqual(s.strokes, [])
        s.perform(.clear, time: 0); s.perform(.undo, time: 0); XCTAssertEqual(s.strokes, old, "clear on an empty sheet is no step")
        s.perform(.undo, time: 0); s.perform(.undo, time: 0); s.perform(.clear, time: 0); s.perform(.redo, time: 0); XCTAssertEqual(s.strokes.count, 1, "redo list stays")
    }

    func testI7_fadeTimes() {
        var s = InkSheet(); let f = InkSheet.fadeTime; s.perform(.fading, time: 0)
        s.begin(at: P(0, 0), pressure: 1, time: 0); s.tick(time: 50 * f); XCTAssertEqual(s.strokes.count, 1); XCTAssertEqual(s.opacity(of: s.strokes[0], time: 50 * f), 1)
        s.end(time: 100); let k = s.strokes[0]; var last = 1.0
        XCTAssertEqual(s.opacity(of: k, time: 100), 1, accuracy: 0.001)
        for i in 0...30 { let o = s.opacity(of: k, time: 100 + f * Double(i) / 20); XCTAssertLessThanOrEqual(o, last); XCTAssertTrue((0...1).contains(o)); last = o }
        XCTAssertEqual(s.opacity(of: k, time: 100 + f), 0, accuracy: 0.001)
        XCTAssertTrue((0...1).contains(s.opacity(of: k, time: 99)))
        s.tick(time: 100 + f * 0.9); XCTAssertEqual(s.strokes.count, 1); s.tick(time: 100 + f * 1.01); XCTAssertEqual(s.strokes, [])
        for c in [InkCommand.pen, .marker] { s.perform(c, time: 0); s.draw(P(0, 0)) }
        s.tick(time: 1e6); XCTAssertEqual(s.strokes.map { s.opacity(of: $0, time: 1e6) }, [1, 1])
    }
    func testI7_fadingIsNoStep() {
        var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); s.perform(.undo, time: 0); s.perform(.fading, time: 0); s.draw(P(200, 0))
        s.perform(.redo, time: 0); XCTAssertEqual(Set(s.starts.map(\.x)), [0, 100, 200], "fading ink keeps the redo list")
        s.perform(.undo, time: 0); XCTAssertEqual(s.starts, [P(0, 0), P(200, 0)], "undo takes back the pen stroke, not the fading one")
        s.perform(.undo, time: 0); XCTAssertEqual(s.starts, [P(200, 0)]); s.perform(.undo, time: 0); XCTAssertEqual(s.starts, [P(200, 0)])
    }
    func testI7_undoNeverBringsFadingBack() {
        for way in 0..<4 {
            var s = InkSheet(); s.draw(P(0, 0)); s.perform(.fading, time: 0); s.draw(P(100, 0)); s.perform(.pen, time: 0); s.draw(P(200, 0))
            switch way {
            case 0: s.perform(.clear, time: 0)
            case 1: s.erase(P(-50, 0), P(250, 0))
            case 2: s.perform(.clear, time: 0); s.tick(time: 99)
            default: s.tick(time: 99); s.perform(.clear, time: 99)
            }
            XCTAssertEqual(s.strokes, []); s.perform(.undo, time: 0.1); XCTAssertEqual(s.starts, [P(0, 0), P(200, 0)], "\(way)")
            s.perform(.undo, time: 0.1); s.perform(.redo, time: 0.1); s.perform(.redo, time: 0.1); XCTAssertEqual(s.strokes, [])
        }
    }
    func testI7_erasingOnlyFadingIsNoStep() {
        var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); s.perform(.undo, time: 0); s.perform(.fading, time: 0); s.draw(P(200, 0)); s.erase(P(200, 0))
        XCTAssertEqual(s.starts, [P(0, 0)]); s.perform(.redo, time: 0); XCTAssertEqual(s.starts, [P(0, 0), P(100, 0)]); s.perform(.undo, time: 0); s.perform(.undo, time: 0); XCTAssertEqual(s.strokes, [])
    }
    func testI7_undoPlacesStrokesInOrder() {
        var s = InkSheet(); s.draw(P(0, 0)); s.perform(.fading, time: 0); s.draw(P(100, 0)); s.erase(P(0, 0)); s.perform(.undo, time: 0); XCTAssertEqual(s.starts, [P(0, 0), P(100, 0)])
    }
    func testI7_undoWhileOldFadingInkIsGone() {
        var s = InkSheet(); s.perform(.fading, time: 0); s.draw(P(50, 0)); s.perform(.pen, time: 0); s.draw(P(0, 0)); s.erase(P(0, 0)); s.tick(time: 60)
        s.perform(.undo, time: 60); XCTAssertEqual(s.starts, [P(0, 0)]); s.perform(.undo, time: 60); s.perform(.redo, time: 60); XCTAssertEqual(s.starts, [P(0, 0)])
    }

    func testI8_toolsAndColors() {
        var s = InkSheet()
        for (c, t) in [(InkCommand.marker, InkTool.marker), (.fading, .fading), (.eraser, .eraser), (.pen, .pen)] { s.perform(c, time: 0); XCTAssertEqual(s.tool, t) }
        for (c, t) in [(InkCommand.marker, InkTool.marker), (.fading, .fading), (.pen, .pen), (.eraser, .pen)] { for (d, k) in [(InkCommand.blue, InkColor.blue), (.red, .red)] {
            s.perform(c, time: 0); s.perform(d, time: 0); XCTAssertEqual(s.tool, t, "\(c) \(d)"); XCTAssertEqual(s.color, k)
        } }
        for c in [InkCommand.undo, .redo, .clear, .thinner, .thicker] { s.perform(.marker, time: 0); s.perform(.blue, time: 0); s.perform(c, time: 0); XCTAssertEqual(s.tool, .marker); XCTAssertEqual(s.color, .blue) }
    }
    func testI8_widths() {
        var s = InkSheet()
        for (c, end) in [(InkCommand.thicker, InkSheet.widths.upperBound), (.thinner, InkSheet.widths.lowerBound), (.thicker, InkSheet.widths.upperBound)] {
            for _ in 0..<100 { let w = s.width; s.perform(c, time: 0); XCTAssertTrue(InkSheet.widths.contains(s.width)); XCTAssertTrue(w == end ? s.width == end : (s.width > w) == (c == .thicker)) }
            XCTAssertEqual(s.width, end)
        }
    }

    func testI9_commandInAStroke() {
        for tool in [InkCommand.pen, .marker, .fading] { for c in InkCommand.allCases {
            var s = InkSheet(); s.perform(tool, time: 0); let w = s.width
            s.begin(at: P(0, 0), pressure: 1, time: 0); s.move(to: P(10, 0), pressure: 1); s.perform(c, time: 7)
            let gone = c == .clear || (c == .undo && tool != .fading)
            XCTAssertEqual(s.strokes.count, gone ? 0 : 1, "\(tool) \(c)")
            if let k = s.strokes.first { XCTAssertEqual(k.endedAt, 7); XCTAssertEqual(k.width, w); XCTAssertEqual(k.color, .red) }
            let old = s.strokes; s.move(to: P(20, 0), pressure: 1); s.end(time: 8); XCTAssertEqual(s.strokes, old)
            if gone, tool != .fading { s.perform(c == .clear ? .undo : .redo, time: 9); XCTAssertEqual(s.strokes.map(\.points.count), [2]) }
        } }
    }
    func testI9_commandInAnEraserMovement() {
        for c in InkCommand.allCases {
            var s = InkSheet(); s.draw(P(0, 0)); s.draw(P(100, 0)); s.draw(P(300, 0)); s.perform(.eraser, time: 0)
            s.begin(at: P(0, 0), pressure: 1, time: 0); s.perform(c, time: 1); let old = s.strokes
            XCTAssertEqual(old.count, c == .undo ? 3 : c == .clear ? 0 : 2, "\(c)")
            s.move(to: P(100, 0), pressure: 1); s.end(time: 2); XCTAssertEqual(s.strokes, old, "the eraser is up after \(c)")
            if c != .undo { s.perform(.undo, time: 3); XCTAssertEqual(s.strokes.count, c == .clear ? 2 : 3, "\(c)") }
        }
    }
}
