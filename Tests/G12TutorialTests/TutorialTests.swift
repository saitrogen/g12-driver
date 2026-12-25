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
        XCTAssert(try XCTUnwrap(all.first { $0.id == "draw" }).attemptText.hasPrefix("Hold row 5, left"))
        XCTAssert(try XCTUnwrap(all.first { $0.id == "wheel" }).attemptText.hasPrefix("Start drawing (hold row 5, left)"))
        XCTAssertNil(try XCTUnwrap(all.first { $0.id == "fine" }).attempt, "without a button there is nothing to try")
        let pen = try XCTUnwrap(all.first { $0.id == "pen" })
        XCTAssert(pen.film.events.contains { if case .say("Lower pen button: Middle Click.") = $0.event { true } else { false } })
    }
    func testNoButtonsAndNoGroups() {
        var s = G12Core.Settings()
        s.profiles = []; s.tabletButtons = Array(repeating: .none, count: 12); s.holdButtons = s.tabletButtons; s.penButtons = [.none, .none]
        XCTAssertEqual(Lesson.all(for: s).count, 10)
    }

    // MARK: Seeing the real pen

    /// A pen and the real engine. Each callback goes to the watcher, as in `Model`.
    private final class Hand: EventSink {
        var watcher = AttemptWatcher(), seen = 0
        let trying: Lesson.Attempt
        private(set) var engine: Engine!
        private var t = 1.0, x = 2048, y = 2048, raw = 1560, button = 0, keys: UInt16 = 0
        init(_ a: Lesson.Attempt) {
            trying = a
            var s = G12Core.Settings(); s.smoothing = 0; s.tapSteadiness = 0; s.keepProportions = false
            engine = Engine(settings: s, mapping: Mapping(settings: s, screen: CGRect(x: 0, y: 0, width: 1600, height: 1000)), sink: self)
            func look(_ e: Tutorial.Event) { if watcher.saw(e, trying: trying) { seen += 1 } }
            engine.onPressed = { look(.pressed($0)) }; engine.onGuide = { look(.guide($0)) }
            engine.onDrawing = { look(.drawing($0)) }; engine.onInk = { s, _ in look(.ink(s)) }; engine.onWheel = { look(.wheel($0)) }
        }
        func wait(_ s: Double) { for _ in 0..<Int(s / 0.006) { send() } }
        func go(_ dx: Double, _ dy: Double, _ s: Double) { let n = Int(s / 0.006), a = x, b = y; for i in 1...n { x = a + Int(dx / 1600 * 4095 * Double(i) / Double(n)); y = b + Int(dy / 1000 * 4095 * Double(i) / Double(n)); send() } }
        func circle(_ r: Double) { let a = Double(x), b = Double(y); for i in 0...200 { let u = Double(i) / 200 * 2 * .pi; x = Int(a + r / 1600 * 4095 * sin(u)); y = Int(b - r / 1000 * 4095 * (1 - cos(u))); send() } }
        func tip(_ down: Bool) { raw = down ? 1200 : 1560; send() }
        func pen(_ b: Int) { button = b; wait(0.05) }
        func key(_ slot: Int, _ down: Bool) { let m = UInt16(1) << Report.keyOrder[slot]; if down { keys |= m } else { keys &= ~m }; wait(0.05) }
        func startDrawing() { wait(0.05); key(1, true); wait(0.4); key(1, false) }
        private func send() {
            var r = Report([6, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 255, 0x33])!
            r.x = x; r.y = y; r.raw = raw; r.penButton = button; r.keys = keys
            t += 0.006; engine.handle(r, at: t); engine.tick(at: t)
        }
        func proximity(entering: Bool, at p: CGPoint) {}
        func move(to p: CGPoint, held: MouseButton?, pressure: Double, clicks: Int) {}
        func button(_ b: MouseButton, down: Bool, at p: CGPoint, pressure: Double, clicks: Int) {}
        func key(code: UInt16, flags: UInt64, down: Bool) {}
        func scroll(lines: Int) {}
        func pan(dx: Double, dy: Double) {}
        func nextScreen() {}
    }

    func testButton() {
        let h = Hand(.button); h.pen(1); h.pen(0); XCTAssertEqual(h.seen, 0, "a pen button is not a tablet button")
        h.key(0, true); XCTAssertEqual(h.seen, 1)
    }
    func testFine() {
        let h = Hand(.fine); h.wait(0.05); h.key(7, true); h.key(7, false); XCTAssertEqual(h.seen, 0, "a short press is not enough")
        h.key(7, true); h.wait(0.5); XCTAssertGreaterThan(h.seen, 0)
    }
    func testDraw() {
        let h = Hand(.draw); h.startDrawing(); XCTAssert(h.engine.drawing)
        h.key(11, true); h.key(11, false); XCTAssertFalse(h.engine.drawing); XCTAssertEqual(h.seen, 0, "nothing was drawn")
        h.startDrawing(); h.tip(true); h.go(200, 50, 0.4); h.tip(false); XCTAssertEqual(h.seen, 0, "not ended yet")
        h.key(11, true); XCTAssertEqual(h.seen, 1)
    }
    func testStraight() {
        let h = Hand(.straight); h.startDrawing(); h.tip(true); h.go(200, 50, 0.4); h.tip(false); XCTAssertEqual(h.seen, 0)
        h.key(2, true); h.wait(0.4); h.tip(true); h.go(200, 50, 0.4); XCTAssertGreaterThan(h.seen, 0)
    }
    func testWheel() {
        let h = Hand(.wheel); h.startDrawing(); h.pen(2); h.wait(0.4); h.pen(0); XCTAssertEqual(h.seen, 0, "nothing was chosen")
        h.pen(2); h.wait(0.3); h.go(0, -120, 0.4); h.pen(0); XCTAssertEqual(h.seen, 1)
    }
    func testShape() {
        let h = Hand(.shape); h.startDrawing(); h.tip(true); h.circle(150); h.tip(false); XCTAssertEqual(h.seen, 0, "no hold, no clean shape")
        h.key(0, true); h.key(0, false); XCTAssertEqual(h.seen, 0, "undo is no shape")
        h.go(0, 100, 0.3); h.tip(true); h.circle(150); h.wait(0.8); XCTAssertEqual(h.seen, 1)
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
        t.go(to: 2, play: false); t.saw(.pressed([4])); XCTAssertEqual(t.done, ["buttons"])
    }
    /// The live window, not a picture made for one moment: SwiftUI must see each moment as new.
    func testFilmsMoveInTheWindow1() async throws { try await films(0..<5) }
    func testFilmsMoveInTheWindow2() async throws { try await films(5..<10) }
    private func films(_ part: Range<Int>) async throws {
        let t = Tutorial(); t.open(settings: .init(), model: nil); defer { t.close() }
        XCTAssertEqual(t.lessons.count, 10)
        let w = try XCTUnwrap(NSApp.windows.first { $0.title == "G12 Tutorial" && $0.contentView != nil }), v = try XCTUnwrap(w.contentView)
        // Only the film: no list at the left, no slider below.
        let film = CGRect(x: 230, y: v.isFlipped ? 20 : v.bounds.height - 480, width: v.bounds.width - 260, height: 460)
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
