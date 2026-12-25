import SwiftUI
import G12Core

/// The script of one tutorial lesson: what the hand does, and when. All places are points on a small pretend screen.
struct Film {
    static let screen = CGRect(x: 0, y: 0, width: 800, height: 500)

    enum Event {
        case say(String)
        /// A tablet or pen button goes down or up. `note` tells the person which one.
        case press(Int, note: String, holds: Bool), release(Int)
        case hint(Int, Action, String)
        case ink(InkCommand), drawing(Bool), snap, wheel(Bool), fine(Bool), straight(Bool)
        /// The next touches only click. / The pen lies still and the mouse moves the cursor.
        case click(Bool), mouse(Bool)
        /// For the pictures of one lesson only.
        case mark(String)
    }
    private struct Move { let from, to: Double, path: (Double) -> CGPoint, pressure: ((Double) -> Double)? }

    private(set) var length = 0.0
    private(set) var events: [(at: Double, event: Event)] = []
    private var moves: [Move] = []
    /// What the voice says, and when.
    private(set) var speech: [(at: Double, text: String, clip: VoiceClip)] = []
    /// Sentences without a clip. Must be empty in a release.
    private(set) var unspoken: [String] = []
    private var place = CGPoint(x: 560, y: 380)
    /// The person's own wheel. Size and speed stay standard, so the script fits.
    var wheel = WheelSetup.standard

    // MARK: Writing a script

    mutating func add(_ e: Event) { events.append((length, e)) }
    /// `voice` = the spoken words, when they are not the same as the text. The next sentence waits for this one.
    mutating func say(_ text: String, voice: String? = nil) {
        letVoiceEnd(pause: 0.3); add(.say(text))
        let words = voice ?? text
        if let c = VoiceClip.all[words] { speech.append((length, words, c)) } else { unspoken.append(words) }
    }
    mutating func letVoiceEnd(pause: Double) { if let s = speech.last { length = max(length, s.at + s.clip.seconds + pause) } }
    mutating func wait(_ seconds: Double) { length += seconds }

    mutating func move(to p: CGPoint, _ seconds: Double = 0.7) {
        let a = place
        follow(seconds, pressure: nil) { u in CGPoint(x: a.x + (p.x - a.x) * u, y: a.y + (p.y - a.y) * u) }
    }
    /// The pen moves along `path` in the air.
    mutating func glide(_ seconds: Double, _ path: @escaping (Double) -> CGPoint) { follow(seconds, pressure: nil, path) }
    /// The tip touches along `path`, then holds still for `rest` seconds.
    mutating func draw(_ seconds: Double, rest: Double = 0, snaps: Bool = false, pressure: @escaping (Double) -> Double = { _ in 0.5 }, _ path: @escaping (Double) -> CGPoint) {
        move(to: path(0), 0.45)
        let start = length
        follow(seconds, pressure: pressure, path)
        guard rest > 0 else { return }
        moves[moves.count - 1] = Move(from: start, to: length + rest, path: { u in path(min(Self.ease(u * (seconds + rest) / seconds), 1)) }, pressure: pressure)
        length += rest
        if snaps { events.append((length - rest + 0.5, .snap)) }
    }
    mutating func tap() { let p = place; add(.click(true)); follow(0.16, pressure: { _ in 0.5 }) { _ in p }; wait(0.05); add(.click(false)) }

    private mutating func follow(_ seconds: Double, pressure: ((Double) -> Double)?, _ path: @escaping (Double) -> CGPoint) {
        moves.append(Move(from: length, to: length + seconds, path: { path(Self.ease($0)) }, pressure: pressure))
        length += seconds; place = path(1)
    }

    /// Holds a button while `work` runs.
    mutating func hold(_ slot: Int, _ note: String, _ work: (inout Film) -> Void) {
        add(.press(slot, note: note, holds: true)); work(&self); add(.release(slot))
    }
    mutating func press(_ slot: Int, _ note: String) {
        add(.press(slot, note: note, holds: false)); wait(0.3); add(.release(slot))
    }

    // MARK: Playing it

    static func ease(_ u: Double) -> Double { let u = min(max(u, 0), 1); return u * u * (3 - 2 * u) }

    /// Where the pen is, and its pressure. nil = the tip does not touch.
    func pen(at t: Double) -> (at: CGPoint, pressure: Double?) {
        guard let m = moves.last(where: { $0.from <= t }) ?? moves.first else { return (place, nil) }
        let u = min(max((t - m.from) / max(m.to - m.from, 0.001), 0), 1)
        return (m.path(u), t < m.to && t >= m.from ? m.pressure?(u) : nil)
    }
    func time(of mark: String) -> Double? { events.first { if case .mark(mark) = $0.event { true } else { false } }?.at }
}

/// Everything in the picture at one moment. The ink, the clean shapes and the wheel come from the driver's own code,
/// so the tutorial always shows what the app really does.
/// A value, not a class: SwiftUI does not draw a view again when it gets the same object with new contents.
struct FilmPlayback {
    let film: Film
    private(set) var time = 0.0
    private(set) var sheet = InkSheet(), drawing = false
    private(set) var wheel: Wheel?, wheelSheet = InkSheet()
    private(set) var pen = CGPoint.zero, pressure: Double?
    private(set) var pressed: (slot: Int, since: Double, holds: Bool)?
    private(set) var note: (text: String, at: Double, end: Double)?
    private(set) var caption: (text: String, at: Double) = ("", 0)
    private(set) var hint: (slot: Int, action: Action, group: String, at: Double)?
    private(set) var fine: CGRect?
    /// The straight line that comes when the pen lifts.
    private(set) var line: (from: CGPoint, to: CGPoint)?
    private(set) var lastTap: (at: CGPoint, time: Double)?
    /// Where the pen lies while the mouse moves the cursor.
    private(set) var parked: CGPoint?
    private var frame = -1, next = 0, straight = false, clicks = false
    private static let rate = 120.0

    init(_ film: Film) { self.film = film; seek(to: 0) }

    mutating func seek(to t: Double) {
        let want = Int(min(max(t, 0), film.length) * Self.rate)
        if want < frame { reset() }
        while frame < want { frame += 1; step(Double(frame) / Self.rate) }
    }

    private mutating func reset() {
        frame = -1; next = 0; straight = false; clicks = false; parked = nil; sheet = InkSheet(); drawing = false; wheel = nil; wheelSheet = InkSheet(); pressure = nil
        pressed = nil; note = nil; caption = ("", 0); hint = nil; fine = nil; line = nil; lastTap = nil
    }

    private mutating func step(_ t: Double) {
        time = t
        let now = film.pen(at: t)
        pen = now.at
        while next < film.events.count, film.events[next].at <= t { perform(film.events[next].event, t); next += 1 }
        if wheel != nil { wheel?.update(pen, at: t) }
        if let p = now.pressure {
            if pressure == nil { lastTap = (pen, t); if clicks {} else if straight { line = (pen, pen) } else { sheet.begin(at: pen, pressure: p, time: t) } }
            else if straight { line?.to = pen }
            else { sheet.move(to: pen, pressure: p) }
        } else if pressure != nil {
            if let l = line { sheet.begin(at: l.from, pressure: 0.5, time: t); sheet.move(to: l.to, pressure: 0.5); line = nil }
            sheet.end(time: t)
        }
        pressure = now.pressure
        sheet.tick(time: t)
    }

    private mutating func perform(_ e: Film.Event, _ t: Double) {
        switch e {
        case let .say(text): caption = (text, t)
        case let .press(slot, text, holds): pressed = (slot, t, holds); note = (text, t, .infinity)
        case .release: pressed = nil; note?.end = t
        case let .hint(slot, a, group): hint = (slot, a, group, t)
        case let .ink(c): sheet.perform(c, time: t)
        case let .drawing(on): drawing = on; sheet = InkSheet()
        case .snap: sheet.snap()
        case .wheel(true): wheel = Wheel(at: pen, in: Film.screen, time: t, setup: film.wheel); wheelSheet = sheet
        case .wheel(false):
            if case let .ink(c)? = wheel?.action { sheet.perform(c, time: t) }
            wheel = nil
        case let .fine(on):
            // The same rule as the driver: the pen stays where it is, and the tablet covers a small part around it.
            let k = 0.35, s = Film.screen
            fine = on ? CGRect(x: s.minX + (pen.x - s.minX) * (1 - k), y: s.minY + (pen.y - s.minY) * (1 - k), width: s.width * k, height: s.height * k) : nil
        case let .straight(on): straight = on
        case let .click(on): clicks = on
        case let .mouse(on): parked = on ? pen : nil
        case .mark: break
        }
    }
}
