import XCTest
import G12Core

// docs/practice.md with a real engine that feeds `Practice`.

private let O = P(x: 700, y: 600)
private func page(_ x: Double, _ y: Double) -> P { P(x: x - O.x, y: y - O.y) }
private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(origin: page(x, y), size: CGSize(width: w, height: h)) }
private let wheelButton = Btn(102, holds: true)
private let endButton = ink(D)

final class PracticeEngineTests: XCTestCase {
    func testE_withoutDrawing() {
        let h = Hand([.hover, .tap([page(1000, 1000), page(1500, 1000)]), .pressure, .penButton, .press(5)], origin: O)
        h.saw(.ready); h.report(1000, 1025); XCTAssertEqual(h.done, 1)
        h.touch(); h.lift(); XCTAssertEqual(h.practice.hits, [0])
        h.stay(0.1); h.glide(to: 1500, 1040); h.touch(); h.lift(); XCTAssertEqual(h.hint, .missed)
        h.glide(to: 1520, 1000); h.stay(0.6); h.touch(); h.lift(); XCTAssertEqual(h.done, 2); XCTAssertNil(h.hint)
        h.stay(0.6); h.glide(to: 1000, 2000); h.touch(900); h.glide(to: 1300, 2000); h.lift(); XCTAssertEqual(h.hint, .startLighter)
        h.stay(0.6); h.glide(to: 1000, 2200); h.touch(1440); h.glide(to: 1300, 2200); h.lift(); XCTAssertEqual(h.hint, .pressHarder)
        h.stay(0.6); h.glide(to: 1000, 2400); h.touch(1440); h.glide(to: 1100, 2400); h.lift(); XCTAssertEqual(h.hint, .tooShort)
        h.stay(0.6); h.glide(to: 1000, 2600); h.touch(1440); h.glide(to: 1100, 2600, steps: 20); for i in 1...30 { h.report(1100 + i * 5, raw: max(900, 1440 - i * 30)) }; h.lift(); XCTAssertEqual(h.done, 3)
        h.penButton(1); XCTAssertEqual(h.done, 4); h.penButton(0); h.press(5); XCTAssertEqual(h.done, 5); XCTAssertNil(h.practice.goal)
    }
    func testE_startAndEnd() {
        let h = Hand([.start(Btn(0, holds: false)), .end(endButton), .start(Btn(1, holds: true)), .end(endButton)], tablet: [0: D], hold: [1: D])
        h.report(); h.press(3); XCTAssertEqual(h.hint, .wrongButton(3)); h.press(0); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
        let other = (0..<12).first { $0 != endButton.slot && Settings.inkSet.tabletButtons[$0] != D && Settings.inkSet.holdButtons[$0] != D }!
        h.press(other); XCTAssertEqual(h.hint, .wrongButton(other)); XCTAssertEqual(h.done, 1)
        h.act(endButton); XCTAssertEqual(h.done, 2); XCTAssertNil(h.hint)
        h.press(1); XCTAssertEqual(h.hint, .holdLonger); XCTAssertEqual(h.done, 2)
        h.down(1); h.stay(0.4); XCTAssertEqual(h.done, 3); h.up(1); h.stay(0.05); XCTAssertNil(h.hint)
        h.act(endButton); XCTAssertEqual(h.done, 4)
    }
    func testE_startByHoldWithAnEarlyTouch() {
        let h = Hand([.start(Btn(1, holds: true))], hold: [1: D]); h.report(); h.down(1); h.stay(0.05); h.touch(); h.stay(0.05); h.up(1); h.lift(); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
    }
    func testE_needsDrawing() {
        let h = Hand([.along(page(1000, 1000), page(1500, 1000))], origin: O)
        h.stroke((1000, 1000), (1500, 1000)); XCTAssertEqual(h.hint, .startDrawing); XCTAssertEqual(h.done, 0)
        h.startDrawing(); XCTAssertNil(h.hint); h.stroke((1000, 1300), (1500, 1300)); XCTAssertEqual(h.hint, .missed)
        h.stroke((1000, 1005), (1500, 1005)); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
    }
    func testE_drawingStartsAgainWithoutAWrongButton() {
        for hold in [false, true] {
            let blue = ink(.ink(.blue)), h = Hand([.color(.blue, blue)], hold: [1: D]); h.startDrawing(); h.engine.stopDrawing(); XCTAssertEqual(h.hint, .startDrawing)
            let start = hold ? 1 : 0
            h.down(start); if hold { XCTAssertEqual(h.hint, .startDrawing, "as the button goes down"); h.stay(0.4) }; XCTAssertTrue(h.drawing); XCTAssertNil(h.hint, "hold \(hold)")
            h.up(start); h.stay(0.05); XCTAssertNil(h.hint); h.act(blue); XCTAssertEqual(h.done, 1)
        }
    }
    func testE_straight() {
        let line = ink(.straightLine)
        for early in [false, true] {
            let h = Hand([.straight(page(1000, 1000), page(1800, 1400))], origin: O); h.startDrawing()
            h.stroke((1000, 1000), (1800, 1400)); XCTAssertEqual(h.hint, .needsButton); XCTAssertEqual(h.done, 0)
            h.down(line.slot); if !early { h.stay(0.4) }; h.stroke((1000, 1600), (1800, 1600)); XCTAssertEqual(h.hint, .missed)
            h.stroke((1810, 1410), (1005, 995)); XCTAssertEqual(h.done, 1, "early \(early)"); XCTAssertNil(h.hint); h.up(line.slot)
        }
    }
    func testE_straightButtonLetGoInTheStroke() {
        let line = ink(.straightLine), h = Hand([.straight(page(1000, 1000), page(1800, 1400))], origin: O); h.startDrawing()
        h.report(1000, 1000); h.down(line.slot); h.stay(0.4); h.touch(); h.glide(to: 1300, 1600); h.up(line.slot); h.glide(to: 1800, 1400); h.lift(); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
    }
    func testE_colorAndUndo() {
        let blue = ink(.ink(.blue)), undo = ink(.ink(.undo))
        let h = Hand([.color(.blue, blue), .undo(undo)]); h.startDrawing()
        h.act(undo); XCTAssertEqual(h.hint, .wrongButton(undo.slot), "the goal is the color")
        h.act(blue); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
        h.act(undo); XCTAssertEqual(h.hint, .drawFirst); XCTAssertEqual(h.done, 1)
        h.stroke((1000, 1000), (1500, 1000)); XCTAssertEqual(h.done, 1); h.act(undo); XCTAssertEqual(h.done, 2); XCTAssertNil(h.hint)
    }
    func testE_chooseByPenButton() {
        let h = Hand([.choose(.ink(.green), wheelButton)]); h.startDrawing(); h.report(2000, 2000)
        h.penButton(2); h.stay(0.2); h.penButton(0); XCTAssertEqual(h.hint, .nothingChosen); XCTAssertEqual(h.done, 0)
        h.stay(0.05); h.report(2000, 2000); h.penButton(2); h.mark(.blue); h.penButton(0); XCTAssertEqual(h.hint, .otherItem(.ink(.blue)), "the hint names the chosen item"); XCTAssertEqual(h.done, 0)
        h.stay(0.05); h.report(2000, 2000); h.penButton(2); h.mark(.green); XCTAssertEqual(h.done, 0); h.penButton(0); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
    }
    func testE_choosePenLeft() {
        let h = Hand([.choose(.ink(.green), wheelButton)]); h.startDrawing(); h.report(2000, 2000); h.penButton(2); h.mark(.green)
        h.quiet(0.3); XCTAssertNil(h.wheel); XCTAssertEqual(h.done, 0, "nothing counts when the pen leaves"); XCTAssertEqual(h.hint, .penLeft)
    }
    func testE_cancel() {
        let h = Hand([.cancel(wheelButton)]); h.startDrawing()
        func open() { h.stay(0.05); h.report(2000, 2000); h.penButton(2); XCTAssertNotNil(h.wheel) }
        open(); h.penButton(0); XCTAssertEqual(h.hint, .goOutFirst)
        open(); h.go(Wheel.angle(group: 0), 50); h.stay(0.05); h.penButton(0); XCTAssertEqual(h.hint, .goToCenter)
        open(); h.mark(.blue); h.penButton(0); XCTAssertEqual(h.hint, .otherItem(.ink(.blue))); XCTAssertEqual(h.done, 0)
        open(); h.go(Wheel.angle(group: 0), 50); h.go(0, 0); h.quiet(0.3); XCTAssertEqual(h.hint, .penLeft, "the pen left"); XCTAssertEqual(h.done, 0)
        h.pen = 0; open(); h.penButton(0); XCTAssertEqual(h.hint, .goOutFirst, "a group of an earlier opening does not count")
        open(); h.go(Wheel.angle(group: 0), 50); h.go(0, 0); XCTAssertNil(h.wheel?.group); XCTAssertEqual(h.done, 0); h.penButton(0); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
    }
    func testE_cancelByTabletButton() {
        // A wheel on a tablet button: it stays down when the pen leaves.
        let slot = Settings.inkSet.holdButtons.firstIndex(of: .none)!
        let h = Hand([.cancel(Btn(slot, holds: true))]); var s = h.engine.settings; s.wheel.button = slot; h.engine.settings = s; h.startDrawing(); h.report(2000, 2000)
        h.down(slot); h.stay(0.4); h.go(Wheel.angle(group: 0), 50); h.go(0, 0); h.quiet(0.3); XCTAssertEqual(h.hint, .penLeft); XCTAssertEqual(h.done, 0)
        h.up(slot); h.report(2001, 2000); h.stay(0.05); h.down(slot); h.stay(0.4); h.go(Wheel.angle(group: 0), 50); h.go(0, 0); h.up(slot); XCTAssertEqual(h.done, 1)
    }
    private func shape(_ kind: Practice.Shape, _ target: CGRect) -> Hand {
        let h = Hand([.shape(kind, target)], origin: O); h.startDrawing(); return h
    }
    private func draw(_ h: Hand, _ path: [(Int, Int)], hold: Bool = true) {
        h.glide(to: path[0].0, path[0].1); h.stay(0.05); h.touch(); for q in path.dropFirst() { h.glide(to: q.0, q.1) }; if hold { h.stay(0.8) }; h.lift(); h.stay(0.05)
    }
    private let box = [(1000, 1000), (1400, 1004), (1397, 1400), (1002, 1397), (1000, 1003)]
    private var circle: [(Int, Int)] { (0...24).map { let a = Double($0) / 24 * 2 * .pi; return (Int(1200 + 200 * cos(a)), Int(1200 + 200 * sin(a))) } }
    func testE_shapeBoxAndCircle() {
        let target = rect(1000, 1000, 400, 400)
        let cases: [(Practice.Shape, [(Int, Int)], [(Int, Int)], Practice.Shape)] = [(.box, box, circle, .circle), (.circle, circle, box, .box)]
        for (kind, path, other, made) in cases {
            let h = shape(kind, target)
            draw(h, path, hold: false); XCTAssertEqual(h.hint, .holdStill, "\(kind)"); XCTAssertEqual(h.done, 0)
            draw(h, other); XCTAssertEqual(h.hint, .otherShape(made), "\(kind)")
            draw(h, path.map { ($0.0 + 900, $0.1) }); XCTAssertEqual(h.hint, .missed, "\(kind)")
            draw(h, path); XCTAssertEqual(h.done, 1, "\(kind)"); XCTAssertNil(h.hint)
        }
    }
    func testE_shapeArrowAndLine() {
        let h = shape(.arrow, rect(1550, 1150, 100, 100))
        let arrow = [(1000, 1200), (1600, 1200), (1550, 1170), (1600, 1200), (1550, 1230)]
        draw(h, arrow.map { ($0.0, $0.1 + 300) }); XCTAssertEqual(h.hint, .missed)
        draw(h, arrow); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
        let l = shape(.line, rect(0, 0, 10, 10)); draw(l, [(2000, 2000), (2500, 2300)]); XCTAssertEqual(l.done, 1)
    }
    func testE_fineAndWrite() {
        let fine = Btn(2, holds: true)
        let h = Hand([.fine(fine), .write(rect(0, 0, 4096, 4096))], origin: O, hold: [2: .fineArea])
        h.report(2000, 2000); h.press(2); XCTAssertEqual(h.hint, .holdLonger); h.press(7); XCTAssertEqual(h.hint, .wrongButton(7))
        h.down(2); h.stay(0.4); XCTAssertEqual(h.done, 1); XCTAssertNil(h.hint)
        h.up(2); h.stay(0.05); h.stroke((1800, 2000), (2400, 2000)); XCTAssertEqual(h.done, 1); XCTAssertEqual(h.hint, .needsButton)
        h.down(2); h.stay(0.4); XCTAssertNotNil(h.guide.area)
        h.stroke((1800, 2000), (1950, 2000)); XCTAssertEqual(h.done, 1, "about 53 points on the screen")
        h.stroke((1800, 2100), (2000, 2100)); XCTAssertEqual(h.done, 2); XCTAssertNil(h.hint)
    }
}
