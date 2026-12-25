import AVFoundation
import SwiftUI
import XCTest
@testable import G12Core
@testable import G12Driver

/// The lessons tell the truth, and the tutorial sees the real actions. The pen here is the real engine with made-up reports.
@MainActor
final class TutorialTests: XCTestCase {
    override class func setUp() { super.setUp(); MainActor.assumeIsolated { _ = NSApplication.shared.setActivationPolicy(.accessory); Narrator.volume = 0 } }
    private func play(_ id: String, settings: G12Core.Settings = .init(), to mark: Double? = nil) throws -> FilmPlayback {
        let l = try XCTUnwrap(Lesson.all(for: settings).first { $0.id == id })
        var p = FilmPlayback(l.film)
        p.seek(to: mark ?? l.film.length)
        return p
    }

    // MARK: The films

    func testEveryLessonHasTextFromStartToEnd() {
        for l in Lesson.all(for: .init()) {
            XCTAssert((8...30).contains(l.film.length), l.id)
            var p = FilmPlayback(l.film)
            p.seek(to: 1); XCTAssertFalse(p.caption.text.isEmpty, l.id)
            p.seek(to: l.film.length); XCTAssertNil(p.pressure, l.id); XCTAssertNil(p.pressed?.slot, l.id); XCTAssertNil(p.wheel, l.id)
        }
    }
    func testGoingBackShowsTheSamePicture() throws {
        let a = try play("wheel", to: 8); var b = try play("wheel")
        b.seek(to: 8)
        XCTAssertEqual(a.sheet.strokes, b.sheet.strokes); XCTAssertEqual(a.pen, b.pen); XCTAssertEqual(a.wheel, b.wheel); XCTAssertEqual(a.caption.text, b.caption.text)
    }
    func testWheelFilmChoosesGreenThenExtraThickThenNothing() throws {
        let s = try play("wheel").sheet
        XCTAssertEqual(s.strokes.map(\.color), [.red, .green, .green]); XCTAssertEqual(s.strokes.last?.width, 12); XCTAssertNil(s.shape)
    }
    func testShapesFilmMakesCircleBoxAndArrow() throws {
        XCTAssertEqual(try play("shapes").sheet.strokes.map(\.points.count), [65, 5, 5])
    }
    func testDrawingIsGoneAtTheEnd() throws {
        let p = try play("draw"); XCTAssertFalse(p.drawing); XCTAssert(p.sheet.strokes.isEmpty)
    }
    func testFineWritingUsesTheDriversSize() throws {
        let l = try XCTUnwrap(Lesson.all(for: .init()).first { $0.id == "fine" })
        var p = FilmPlayback(l.film), area: CGRect?
        for t in stride(from: 0, to: l.film.length, by: 0.1) { p.seek(to: t); area = p.fine ?? area }
        XCTAssertEqual(try XCTUnwrap(area).width, 800 * Engine.fineScale, accuracy: 0.01)
    }

    // MARK: The person's own buttons

    func testLessonsFollowTheSettings() throws {
        var s = G12Core.Settings()
        s.holdButtons[1] = .none; s.holdButtons[8] = .drawOnScreen; s.holdButtons[7] = .none; s.penButtons = [.middleClick, .none]
        let all = Lesson.all(for: s)
        XCTAssertEqual(try XCTUnwrap(all.first { $0.id == "draw" }).steps.first?.text, "Hold row 5, left to start drawing.")
        XCTAssertEqual(try XCTUnwrap(all.first { $0.id == "wheel" }).steps.first?.goal, .start(.init(8, holds: true)))
        let fine = try XCTUnwrap(all.first { $0.id == "fine" }); XCTAssert(fine.steps.isEmpty); XCTAssertNotNil(fine.missing, "it says how to add the button")
        let pen = try XCTUnwrap(all.first { $0.id == "pen" })
        XCTAssert(pen.film.events.contains { if case .say("Lower pen button: Middle Click.") = $0.event { true } else { false } })
    }
    func testNoButtonsAndNoGroups() {
        var s = G12Core.Settings()
        s.profiles = []; s.tabletButtons = Array(repeating: .none, count: 12); s.holdButtons = s.tabletButtons; s.penButtons = [.none, .none]
        XCTAssertEqual(Lesson.all(for: s).count, 10)
        for id in ["buttons", "fine", "draw", "straight", "wheel", "shapes"] { let l = Lesson.all(for: s).first { $0.id == id }!; XCTAssert(l.steps.isEmpty, id); XCTAssertNotNil(l.missing, id) }
    }
    func testTheWheelLessonFollowsThePersonsWheel() throws {
        var s = G12Core.Settings()
        func film() throws -> InkSheet { XCTAssert(s.wheel.isValid); return try play("wheel", settings: s).sheet }
        s.wheel.groups = [.init(.width, [.ink(.thin), .ink(.thick)]), .init(.color, [.ink(.white), .ink(.blue)])]; s.wheel.button = 101; s.wheel.size = 1.5; s.wheel.dwellTime = 1
        let sheet = try film(); XCTAssertEqual(sheet.color, .blue); XCTAssertEqual(sheet.width, 6)
        let l = try XCTUnwrap(Lesson.all(for: s).first { $0.id == "wheel" }), w = Practice.Button(101, holds: false)
        XCTAssertEqual(l.steps.map(\.goal).dropFirst().dropLast(), [.choose(.ink(.blue), w), .choose(.ink(.thick), w), .cancel(w)])
        // Any wheel gives a film and steps, also with one item only.
        for k in WheelSetup.Kind.allCases { for a in WheelSetup.standardGroup(k).items {
            s.wheel = .standard; s.wheel.groups = [.init(k, [a])]; _ = try film()
            XCTAssertEqual(Lesson.all(for: s).first { $0.id == "wheel" }?.steps.count, a == .drawOnScreen ? 3 : 4)
        } }
    }
    func testNoStepAsksForAShortcutThatMacOSTakes() {
        for p in Preset.allCases {
            var s = G12Core.Settings(); s.tabletButtons = p.tabletButtons; s.holdButtons = p.holdButtons
            for case let .press(slot) in Lesson.all(for: s).first(where: { $0.id == "buttons" })!.steps.map(\.goal) {
                XCTAssert(PracticePlan.stays(s.tabletButtons[slot])); XCTAssertFalse(["Screenshot", "Next Tab", "Go Back", "Terminal"].contains(s.tabletButtons[slot].title))
            }
        }
    }

    // MARK: Doing the lessons in the window

    /// A pen and the real engine. Each callback goes to the tutorial, as in `Model`. The page gets the pen only while drawing is off, as in macOS.
    private final class Hand: EventSink {
        let tutorial: Tutorial, screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        private(set) var engine: Engine!
        private var t = 1.0, x = 2048, y = 2048, raw = 1560, button = 0, keys: UInt16 = 0
        var at = CGPoint(x: 800, y: 500)
        init(_ tutorial: Tutorial, _ s: G12Core.Settings) {
            self.tutorial = tutorial
            var s = s; s.smoothing = 0; s.tapSteadiness = 0; s.keepProportions = false; s.profiles = []
            engine = Engine(settings: s, mapping: Mapping(settings: s, screen: screen), sink: self)
            func tell(_ e: Practice.Event) { MainActor.assumeIsolated { tutorial.saw(e) } }
            engine.onPressed = { tell(.pressed($0)) }; engine.onGuide = { tell(.guide($0)) }
            engine.onDrawing = { tell(.drawing($0)) }; engine.onInk = { s, _ in tell(.ink(s)) }; engine.onWheel = { tell(.wheel($0)) }
        }
        var origin: CGPoint { MainActor.assumeIsolated { tutorial.pad?.origin ?? .zero } }
        func wait(_ s: Double) { for _ in 0..<max(Int(s / 0.006), 1) { send() } }
        /// To a point on the page.
        func go(_ p: CGPoint, _ s: Double = 0.3) {
            let from = at, to = CGPoint(x: p.x + origin.x, y: p.y + origin.y), n = Int(s / 0.006)
            for i in 1...n { let u = Double(i) / Double(n); place(CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * u)); send() }
        }
        func by(_ dx: Double, _ dy: Double, _ s: Double) { go(CGPoint(x: at.x + dx - origin.x, y: at.y + dy - origin.y), s) }
        private func place(_ p: CGPoint) { at = p; x = Int((p.x / screen.width * 4096).rounded()); y = Int((p.y / screen.height * 4096).rounded()) }
        func tip(_ down: Bool, _ raw: Int = 1200) { self.raw = down ? raw : 1560; send() }
        func line(_ a: CGPoint, _ b: CGPoint) { go(a); tip(true); go(b, 0.5); tip(false); wait(0.05) }
        func pen(_ b: Int) { button = b; wait(0.05) }
        func key(_ slot: Int, _ down: Bool) { let m = UInt16(1) << Report.keyOrder[slot]; if down { keys |= m } else { keys &= ~m }; wait(0.05) }
        func press(_ slot: Int) { key(slot, true); key(slot, false) }
        func hold(_ slot: Int, _ s: Double = 0.4) { key(slot, true); wait(s) }
        private func send() {
            var r = Report([6, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 255, 0x33])!
            r.x = x; r.y = y; r.raw = raw; r.penButton = button; r.keys = keys
            t += 0.006; engine.handle(r, at: t); engine.tick(at: t)
        }
        private func touch(_ f: Practice.Phase, _ p: CGPoint, _ pressure: Double) { MainActor.assumeIsolated { tutorial.touched(f, p, pressure: pressure, isPen: true) } }
        func proximity(entering: Bool, at p: CGPoint) {}
        func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) { if !engine.drawing { touch(held == .left ? .move : .hover, p, pressure) } }
        func button(_ b: MouseButton, down: Bool, at p: CGPoint, pressure: Double, clicks: Int) { if b == .left { touch(down ? .down : .up, p, pressure) } }
        func key(code: UInt16, flags: UInt64, down: Bool) {}
        func scroll(lines: Int) {}
        func pan(dx: Double, dy: Double) {}
        func nextScreen() {}
    }
    private func open(_ id: String, _ s: G12Core.Settings = .init()) throws -> (Tutorial, Hand) {
        let t = Tutorial(); t.open(settings: s, model: nil)
        t.go(to: try XCTUnwrap(t.lessons.firstIndex { $0.id == id }), play: false)
        RunLoop.main.run(until: Date() + 0.3)
        XCTAssertNotNil(t.pad?.origin)
        return (t, Hand(t, s))
    }
    private func finish(_ t: Tutorial, _ id: String, line: UInt = #line) {
        XCTAssert(t.isDone, "\(id): \(t.practice)", line: line); XCTAssertEqual(t.done, [id], line: line)
        picture(t, "\(id)-done"); t.close()
    }
    /// For a look by eye: G12_PICTURES=<folder>.
    private func picture(_ t: Tutorial, _ name: String) {
        RunLoop.main.run(until: Date() + 0.15)
        guard let folder = ProcessInfo.processInfo.environment["G12_PICTURES"], let v = NSApp.windows.first(where: { $0.title == "G12 Tutorial" && $0.contentView != nil })?.contentView,
              let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/\(name).png"))
    }

    func testDoPen() throws {
        let (t, h) = try open("pen")
        h.go(CGPoint(x: 300, y: 320)); h.tip(true); h.tip(false); XCTAssertEqual(t.practice.hint, .missed); picture(t, "pen-hint")
        for (i, d) in PracticePlan.dots.enumerated() { h.go(d); h.tip(true); h.tip(false); if i < 2 { XCTAssertEqual(t.practice.hits.count, i + 1) } }
        XCTAssertEqual(t.practice.done, 1)
        h.line(CGPoint(x: 90, y: 400), CGPoint(x: 500, y: 400)); XCTAssertEqual(t.practice.hint, .startLighter)
        h.go(CGPoint(x: 90, y: 400)); for i in 0...20 { h.tip(true, 1440 - i * 20); h.by(20, 0, 0.03) }; h.tip(false); XCTAssertEqual(t.practice.done, 2)
        h.pen(1); h.pen(0); finish(t, "pen")
    }
    func testDoButtons() throws {
        let (t, h) = try open("buttons")
        let slots = t.lesson!.steps.compactMap { if case let .press(s) = $0.goal { s } else { nil } }; XCTAssertEqual(slots.count, 3)
        h.press(5); XCTAssertEqual(t.practice.hint, .wrongButton(5)); picture(t, "buttons-hint")
        slots.forEach(h.press); finish(t, "buttons")
    }
    func testDoFine() throws {
        let (t, h) = try open("fine"), b = PracticePlan.box
        h.press(7); XCTAssertEqual(t.practice.hint, .holdLonger)
        h.go(CGPoint(x: b.minX + 20, y: b.midY)); h.hold(7); XCTAssertEqual(t.practice.done, 1)
        h.tip(true); for _ in 0..<4 { h.by(100, 40, 0.1); h.by(0, -40, 0.1) }; h.tip(false); finish(t, "fine")
    }
    func testDoDraw() throws {
        let (t, h) = try open("draw"), l = PracticePlan.heading
        h.press(1); XCTAssertEqual(t.practice.hint, .holdLonger)
        h.hold(1); h.key(1, false); XCTAssert(h.engine.drawing); XCTAssertEqual(t.practice.done, 1)
        h.line(CGPoint(x: 90, y: 400), CGPoint(x: 400, y: 400)); XCTAssertEqual(t.practice.hint, .missed); h.press(0)
        h.line(l.from, l.to); XCTAssertEqual(t.practice.done, 2)
        h.press(11); XCTAssertEqual(t.practice.hint, .startDrawing); picture(t, "draw-hint"); h.hold(1); h.key(1, false); XCTAssertNil(t.practice.hint)
        h.press(7); XCTAssertEqual(t.practice.done, 3); h.press(0); XCTAssertEqual(t.practice.hint, .drawFirst)
        h.line(l.from, l.to); h.press(0); XCTAssertEqual(t.practice.done, 4); h.press(11); finish(t, "draw")
    }
    func testDoStraight() throws {
        let (t, h) = try open("straight"), a = PracticePlan.lineA, b = PracticePlan.lineB
        h.hold(1); h.key(1, false); h.line(a.from, a.to); XCTAssertEqual(t.practice.hint, .needsButton)
        h.hold(2); h.line(a.from, a.to); XCTAssertEqual(t.practice.done, 2); h.line(b.to, b.from); XCTAssertEqual(t.practice.done, 3); h.key(2, false)
        h.press(11); finish(t, "straight")
    }
    func testDoWheelWithEachSetup() throws {
        var mine = G12Core.Settings(); mine.wheel.button = 0; mine.wheel.size = 0.7; mine.wheel.groups.reverse()
        for s in [G12Core.Settings(), mine] {
            let (t, h) = try open("wheel", s), w = s.wheel, picks = WheelPicks(w), k = w.size
            func down() { if w.button > 100 { h.pen(w.button - 100) } else { h.hold(w.button) } }
            func up() { if w.button > 100 { h.pen(0) } else { h.key(w.button, false) } }
            func out(_ p: WheelPicks.Pick) {
                let a = w.angle(group: p.group) * .pi / 180, b = w.angle(group: p.group, item: p.item) * .pi / 180
                h.by(50 * k * sin(a), -50 * k * cos(a), 0.1); h.wait(w.dwellTime + 0.05); h.by(k * (118 * sin(b) - 50 * sin(a)), -k * (118 * cos(b) - 50 * cos(a)), 0.2)
            }
            h.go(CGPoint(x: 300, y: 300)); h.hold(1); h.key(1, false)
            down(); up(); XCTAssertEqual(t.practice.hint, .nothingChosen)
            down(); out(picks.first); up(); XCTAssertEqual(t.practice.done, 2); h.go(CGPoint(x: 300, y: 300)); picture(t, "wheel-\(w.button)")
            down(); out(picks.second!); up(); XCTAssertEqual(t.practice.done, 3); h.go(CGPoint(x: 300, y: 300))
            down(); h.by(0, -50 * k, 0.1); up(); XCTAssertEqual(t.practice.hint, .goToCenter); h.go(CGPoint(x: 300, y: 300))
            down(); h.by(0, -50 * k, 0.1); h.by(0, 50 * k, 0.1); up(); XCTAssertEqual(t.practice.done, 4)
            h.press(11); finish(t, "wheel")
        }
    }
    func testDoShapes() throws {
        let (t, h) = try open("shapes"), b = PracticePlan.bar, r = PracticePlan.title.insetBy(dx: -12, dy: -10), d = PracticePlan.dot
        func around(hold: Double) {
            func p(_ u: Double) -> CGPoint { CGPoint(x: b.midX + 60 * sin(u), y: b.midY - 110 * cos(u)) }
            h.go(p(0)); h.tip(true); for i in 1...100 { h.go(p(Double(i) / 100 * 2 * .pi), 0.013) }; h.wait(hold); h.tip(false); h.wait(0.05)
        }
        h.hold(1); h.key(1, false); around(hold: 0.05); XCTAssertEqual(t.practice.hint, .holdStill); h.press(0)
        around(hold: 0.7); XCTAssertEqual(t.practice.done, 2)
        h.go(r.origin); h.tip(true); for p in [CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), r.origin] { h.go(p, 0.3) }; h.wait(0.7); h.tip(false); XCTAssertEqual(t.practice.done, 3)
        h.go(CGPoint(x: d.x - 200, y: d.y)); h.tip(true); h.go(d, 0.4); h.by(-40, -28, 0.1); h.by(40, 28, 0.1); h.by(-40, 28, 0.1); h.wait(0.7); h.tip(false); XCTAssertEqual(t.practice.done, 4)
        h.press(11); finish(t, "shapes")
    }
    func testConnect() throws {
        let (t, h) = try open("connect"); t.saw(.ready); XCTAssertEqual(t.practice.done, 1); h.go(CGPoint(x: 300, y: 300)); finish(t, "connect")
    }
    func testTheOtherPages() throws { for id in ["apps", "health", "free"] { let (t, _) = try open(id); picture(t, id); XCTAssert(t.lesson!.steps.isEmpty); t.close() } }

    /// The window is open and nobody draws. The voice is off, because a clip needs a little time to end.
    func testNoCPUWhileNobodyDraws() async throws {
        func used() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        for id in ["pen", "buttons", "free"] {
            let (t, h) = try open(id); h.go(CGPoint(x: 300, y: 300)); h.tip(true); h.by(50, 0, 0.1); h.tip(false)
            try await Task.sleep(for: .seconds(1)); let before = used(); try await Task.sleep(for: .seconds(3))
            XCTAssertLessThan((used() - before) / 3, 0.01, id); t.close()
        }
    }
    func testAnActionPausesTheFilm() throws {
        let (t, h) = try open("pen"); defer { t.close() }
        t.play(); h.go(CGPoint(x: 300, y: 320)); XCTAssert(t.playing, "the pen in the air does not")
        h.tip(true); XCTAssertFalse(t.playing); h.tip(false)
        t.play(); t.touched(.down, .zero, pressure: 1, isPen: false); XCTAssertFalse(t.playing, "the mouse too")
        t.play(); h.press(0); XCTAssertFalse(t.playing); t.play(); h.hold(1); XCTAssertFalse(t.playing)
    }
    func testTheMouseTicksNothing() throws {
        let (t, h) = try open("pen"); defer { t.close() }
        for d in PracticePlan.dots { let p = CGPoint(x: h.origin.x + d.x, y: h.origin.y + d.y); t.touched(.down, p, pressure: 1, isPen: false); t.touched(.up, p, pressure: 0, isPen: false) }
        XCTAssertEqual(t.practice, .init())
    }
    func testWithATabletTheTutorialWaitsAfterTheFilm() async throws {
        for works in [true, false] {
            let (t, _) = try open("pen"); if works { t.saw(.ready) }
            t.seek(to: t.lesson!.film.length - 0.1); t.play(); try await Task.sleep(for: .milliseconds(1700))
            XCTAssertEqual(t.lesson?.id, works ? "pen" : "buttons")
            if works { XCTAssertNotNil(t.narrator.player, "the voice reads the step") }
            t.close()
        }
    }

    /// The mark must survive the way through macOS. The keys go only to this process.
    func testDriverKeysStopAtTheWindow() throws {
        let (t, _) = try open("pen"); defer { t.close() }
        func key(_ code: UInt16, _ flags: CGEventFlags, marked: Bool) throws -> NSEvent {
            let c = try XCTUnwrap(CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: true)); c.flags = flags
            if marked { c.setIntegerValueField(.eventSourceUserData, value: SystemEvents.mark) }
            return try XCTUnwrap(NSEvent(cgEvent: c))
        }
        let w = try XCTUnwrap(NSApp.windows.first { $0.title == "G12 Tutorial" && $0.contentView != nil })
        XCTAssertTrue(t.takes(try key(13, .maskCommand, marked: true))); XCTAssertFalse(t.takes(try key(13, .maskCommand, marked: false)), "the real keyboard")
        let pad = try XCTUnwrap(t.pad)
        let down = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 900, y: 300), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        pad.mouseDown(with: down); XCTAssertEqual(pad.lines.count, 1)
        _ = t.takes(try key(6, .maskCommand, marked: true)); XCTAssertEqual(pad.lines.count, 0, "Undo")
        _ = t.takes(try key(6, [.maskCommand, .maskShift], marked: true)); XCTAssertEqual(pad.lines.count, 1, "Redo")
    }

    /// The settings tab, for a look by eye, and with a small wheel.
    func testWheelSettingsPicture() throws {
        var small = WheelSetup.standard; small.groups.remove(at: 1); small.groups[0].items.removeLast(2); small.size = 0.8
        let v = NSHostingView(rootView: WheelSettingsView(setup: .constant(small), trial: { _ in }).formStyle(.grouped).frame(width: 660, height: 740)); v.frame = NSRect(x: 0, y: 0, width: 660, height: 740)
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = v
        RunLoop.main.run(until: Date() + 0.4)
        let r = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds)); v.cacheDisplay(in: v.bounds, to: r)
        if let f = ProcessInfo.processInfo.environment["G12_PICTURES"] { try r.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(f)/settings-wheel.png")) }
    }

    // MARK: The window

    func testPictureOfTheWindow() throws {
        let t = Tutorial()
        t.open(settings: .init(), model: nil); defer { t.close() }
        t.go(to: 7, play: false); t.seek(to: 7.6)
        let w = try XCTUnwrap(NSApp.windows.first { $0.title == "G12 Tutorial" && $0.contentView != nil }), v = try XCTUnwrap(w.contentView)
        RunLoop.main.run(until: Date() + 0.5)
        let r = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds)); v.cacheDisplay(in: v.bounds, to: r)
        if let f = ProcessInfo.processInfo.environment["G12_PICTURE"] { try r.representation(using: .png, properties: [:])?.write(to: URL(filePath: f)) }
        t.saw(.wheel(nil)); XCTAssert(t.done.isEmpty)
    }
    /// The live window, not a picture made for one moment: SwiftUI must see each moment as new.
    func testFilmsMoveInTheWindow1() async throws { try await films(0..<5) }
    func testFilmsMoveInTheWindow2() async throws { try await films(5..<10) }
    private func films(_ part: Range<Int>) async throws {
        let t = Tutorial(); t.open(settings: .init(), model: nil); defer { t.close() }
        XCTAssertEqual(t.lessons.count, 11)
        let w = try XCTUnwrap(NSApp.windows.first { $0.title == "G12 Tutorial" && $0.contentView != nil }), v = try XCTUnwrap(w.contentView)
        // Only the film: no list at the left, no slider below.
        let film = CGRect(x: 90, y: v.isFlipped ? 60 : v.bounds.height - 340, width: 480, height: 280)
        let folder = ProcessInfo.processInfo.environment["G12_PICTURES"]
        func picture(_ name: String) throws -> Data {
            let r = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: film)); v.cacheDisplay(in: film, to: r)
            if let folder { try r.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/\(name).png")) }
            return Data(bytes: try XCTUnwrap(r.bitmapData), count: r.bytesPerRow * r.pixelsHigh)
        }
        for i in part {
            let l = t.lessons[i]
            t.go(to: i)
            // Some films start with a still picture for up to 2.6 s.
            var seen: [Data] = []; let start = Date()
            while seen.count < 4, Date().timeIntervalSince(start) < 7 {
                try await Task.sleep(for: .milliseconds(250))
                let p = try picture("\(i)-play\(seen.count)"); if !seen.contains(p) { seen.append(p) }
            }
            XCTAssertGreaterThanOrEqual(seen.count, 3, "\(l.title) stands still")
            // A move of the slider while the film is paused shows that place too.
            t.seek(to: 3); try await Task.sleep(for: .milliseconds(150)); let a = try picture("\(i)-seek0")
            t.seek(to: l.film.length * 0.6); try await Task.sleep(for: .milliseconds(150))
            XCTAssertNotEqual(a, try picture("\(i)-seek1"), "\(l.title) does not follow the slider")
        }
    }

    // MARK: The voice

    func testEachSentenceHasAClipAndNoneIsCutOff() throws {
        for l in TutorialPreview.voiceSettings.flatMap({ Lesson.all(for: $0) }) {
            XCTAssertEqual(l.film.unspoken, [], l.id)
            XCTAssertEqual(l.film.speech.count, l.film.events.filter { if case .say = $0.event { true } else { false } }.count, l.id)
            for (a, b) in zip(l.film.speech, l.film.speech.dropFirst()) { XCTAssertGreaterThanOrEqual(b.at, a.at + a.clip.seconds + 0.29, "\(l.id): \(b.text)") }
            for s in l.film.speech {
                let p = try AVAudioPlayer(contentsOf: XCTUnwrap(s.clip.url, s.clip.file))
                XCTAssertEqual(p.duration, s.clip.seconds, accuracy: 0.1, s.text); XCTAssertLessThan(s.at + p.duration, l.film.length, s.text)
            }
        }
        let used = Set(TutorialPreview.voiceLines.compactMap { VoiceClip.all[$0]?.file }).sorted()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: "Resources/Voice").filter { $0.hasSuffix(".m4a") }.sorted(), used)
    }
    func testTheVoiceFollowsThePlayer() async throws {
        let key = "tutorialVoiceOff", before = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        let t = Tutorial(); t.open(settings: .init(), model: nil); defer { t.close() }
        func now() throws -> AVAudioPlayer { let p = try XCTUnwrap(t.narrator.player); XCTAssert(p.isPlaying); return p }
        func rest(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }
        t.go(to: 8); let speech = t.lessons[8].film.speech
        try await rest(600); XCTAssertEqual(try now().url?.lastPathComponent, speech[0].clip.file)
        t.pause(); XCTAssertNil(t.narrator.player)
        // In the middle of the second sentence.
        t.seek(to: speech[1].at + 1); try await rest(300); XCTAssertNil(t.narrator.player, "silent while paused")
        t.play(); try await rest(400)
        XCTAssertEqual(try now().url?.lastPathComponent, speech[1].clip.file)
        XCTAssertEqual(try now().currentTime, t.time(at: Date()) - speech[1].at, accuracy: 0.25)
        t.voiceOn = false; XCTAssertNil(t.narrator.player); XCTAssert(t.playing); XCTAssertFalse(Tutorial().voiceOn, "remembered")
        t.voiceOn = true; try await rest(200); _ = try now()
        // The next sentence comes by itself.
        t.seek(to: speech[2].at - 0.3); t.play(); try await rest(800); XCTAssertEqual(try now().url?.lastPathComponent, speech[2].clip.file)
        t.go(to: 0, play: false); XCTAssertNil(t.narrator.player)
        t.play(); try await rest(700); let p = try now(); t.close(); XCTAssertFalse(p.isPlaying); XCTAssertNil(t.narrator.player)
    }
    func testNothingRunsAfterClose() {
        let t = Tutorial()
        t.open(settings: .init(), model: nil); t.go(to: 0); XCTAssert(t.playing)
        t.close(); XCTAssertFalse(t.playing); XCTAssertFalse(t.isOpen); XCTAssert(t.lessons.isEmpty)
    }
}
