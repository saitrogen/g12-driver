import SwiftUI
import G12Core

/// One short film, and the thing the person then does with the real pen.
struct Lesson: Identifiable {
    /// What the person tries. The tutorial waits for the real event from the driver.
    enum Attempt { case ready, tap, button, fine, draw, straight, wheel, shape }
    let id: String, title: String, symbol: String
    var film: Film
    /// What is on the pretend screen, below the ink.
    var content: (FilmPlayback) -> AnyView = { _ in AnyView(Desk()) }
    /// Above the ink.
    var above: ((FilmPlayback) -> AnyView)?
    /// Fills the whole picture, in place of the tablet and the screen.
    var wide: ((FilmPlayback) -> AnyView)?
    var attempt: Attempt?, attemptText = ""
}

/// Finds buttons in the person's own settings, so each lesson shows the button that really works on this Mac.
struct ButtonFinder {
    let settings: G12Core.Settings
    /// The buttons that work while the tutorial is in front.
    let here: G12Core.Settings
    init(_ s: G12Core.Settings) { settings = s; here = s.resolved(for: Bundle.main.bundleIdentifier) }

    struct Place { let slot: Int, holds: Bool
        var name: String { ButtonFinder.name(slot) }
        /// "Hold row 1, right"
        var order: String { "\(holds ? "Hold" : "Press") \(name)" }
        /// The voice cannot know each button.
        var spoken: String { "\(holds ? "Hold" : "Press") the button shown here" }
    }
    static func name(_ slot: Int) -> String {
        switch slot {
        case 101: "the lower pen button"
        case 102: "the upper pen button"
        default: "row \(slot / 2 + 1), \(slot % 2 == 0 ? "left" : "right")"
        }
    }
    static func find(_ a: Action, tablet: [Action], hold: [Action], pen: [Action]) -> Place? {
        if let i = tablet.firstIndex(of: a) { return Place(slot: i, holds: false) }
        if let i = hold.firstIndex(of: a) { return Place(slot: i, holds: true) }
        return pen.firstIndex(of: a).map { Place(slot: 101 + $0, holds: false) }
    }
    func find(_ a: Action) -> Place? { Self.find(a, tablet: here.tabletButtons, hold: here.holdButtons, pen: here.penButtons) }
    /// While drawing on the screen, the buttons are always the same.
    static func whileDrawing(_ a: Action) -> Place {
        let s = G12Core.Settings.inkSet
        return find(a, tablet: s.tabletButtons, hold: s.holdButtons, pen: s.penButtons) ?? Place(slot: 0, holds: false)
    }
}

@MainActor
extension Lesson {
    static func all(for s: G12Core.Settings) -> [Lesson] {
        let f = ButtonFinder(s)
        let start = f.find(.drawOnScreen)
        return [connect, pen(f), buttons(f), apps(s), fine(f), draw(f), straight(f), wheel, shapes, health].map { l in
            var l = l
            l.film.letVoiceEnd(pause: 0.5)
            guard [.straight, .wheel, .shape].contains(l.attempt) else { return l }
            // These work only while drawing, so the person must know how to start it.
            if let start { l.attemptText = l.attemptText.replacingOccurrences(of: "Start drawing", with: "Start drawing (\(start.order.lowercased()))") } else { l.attempt = nil }
            return l
        }
    }

    private static let drawingGroup = "Drawing on the screen", everywhere = "All other apps"

    // MARK: Hand movements

    /// Loops, like fast handwriting.
    private static func loops(_ x: Double, _ y: Double, width: Double, height: Double, count: Double = 5) -> (Double) -> CGPoint {
        { u in let a = u * count * 2 * .pi; return CGPoint(x: x + width * u + height * 0.45 * (1 - cos(a)), y: y - height / 2 * sin(a) - height * 0.12 * sin(a * 0.37)) }
    }
    private static func shaky(_ a: CGPoint, _ b: CGPoint, by shake: Double = 5) -> (Double) -> CGPoint {
        { u in
            let w = shake * sin(u * 17) * sin(u * .pi), dx = b.x - a.x, dy = b.y - a.y, l = max(hypot(dx, dy), 1)
            return CGPoint(x: a.x + dx * u - dy / l * w, y: a.y + dy * u + dx / l * w)
        }
    }
    private static func roughCircle(_ c: CGPoint, _ rx: Double, _ ry: Double) -> (Double) -> CGPoint {
        { u in let a = u * 2.03 * .pi - 1.9, k = 1 + 0.05 * sin(3 * a) + 0.03 * sin(5 * a + 1); return CGPoint(x: c.x + rx * k * cos(a), y: c.y + ry * k * sin(a)) }
    }
    private static func corners(_ p: [CGPoint]) -> (Double) -> CGPoint {
        { u in
            let n = Double(p.count - 1), i = min(Int(u * n), p.count - 2), v = u * n - Double(i)
            let w = 3 * sin(u * 31)
            return CGPoint(x: p[i].x + (p[i + 1].x - p[i].x) * v + w, y: p[i].y + (p[i + 1].y - p[i].y) * v + w * 0.6)
        }
    }

    // MARK: Lessons

    private static let connect: Lesson = {
        var f = Film()
        f.wait(0.4); f.say("Plug in the tablet. Its blue light goes on."); f.wait(0.6)
        f.add(.mark("plug")); f.wait(2.4)
        // The pen cannot move the cursor before both are on.
        let home = CGPoint(x: 560, y: 380)
        f.say("macOS asks for two permissions. Allow both with the mouse or trackpad.")
        f.add(.mark("ask")); f.add(.mouse(true)); f.move(to: CGPoint(x: 545, y: 232), 1.4); f.tap(); f.add(.mark("one")); f.wait(0.7)
        f.move(to: CGPoint(x: 545, y: 302), 0.6); f.tap(); f.add(.mark("two")); f.wait(1.2)
        f.move(to: home, 0.4); f.add(.mouse(false)); f.add(.mark("icon"))
        f.say("The pen icon in the menu bar shows that the driver runs. Click it for the menu.")
        f.wait(0.5); f.move(to: Desk.icon, 1.2); f.wait(3)
        return Lesson(id: "connect", title: "Connect", symbol: "cable.connector", film: f, content: { p in
            func on(_ m: String) -> Bool { p.time >= (p.film.time(of: m) ?? .infinity) }
            return AnyView(ZStack(alignment: .topLeading) {
                Desk(page: false, works: on("two"), glow: on("icon"))
                if on("ask"), !on("icon") {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Privacy & Security").font(.system(size: 20, weight: .bold)).padding(.bottom, 12)
                        permission("Accessibility", "moves the cursor and presses keys", on("one"))
                        Divider()
                        permission("Input Monitoring", "reads the tablet", on("two"))
                    }.padding(24).frame(width: 420, height: 210).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14)).offset(x: 170, y: 140)
                }
            })
        }, attempt: .ready, attemptText: "Connect the tablet and allow both permissions.")
    }()

    private static func permission(_ name: String, _ use: String, _ on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 17, weight: .semibold)); Text(use).font(.system(size: 14)).foregroundStyle(.secondary) }
            Spacer()
            Capsule().fill(on ? Color.green : Color(white: 0.4)).frame(width: 46, height: 26)
                .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(3) }
        }.frame(height: 69)
    }

    private static func pen(_ b: ButtonFinder) -> Lesson {
        var f = Film()
        f.add(.ink(.blue)); f.add(.ink(.thick))
        f.say("Hold the pen just above the tablet: the cursor moves. It does not click.")
        f.move(to: CGPoint(x: 330, y: 180), 1.3); f.move(to: CGPoint(x: 600, y: 300), 1.2); f.wait(0.4)
        f.say("Tap to click."); f.move(to: CGPoint(x: 655, y: 113), 0.9); f.tap(); f.add(.mark("tap")); f.wait(1.2)
        f.say("Press harder for a thicker line.")
        f.draw(2.4, pressure: { 0.05 + 0.95 * $0 }, shaky(CGPoint(x: 120, y: 300), CGPoint(x: 640, y: 250), by: 24)); f.wait(1)
        for (slot, which) in [(101, "Lower"), (102, "Upper")] {
            let a = b.here.penButtons[slot - 101]
            f.say("\(which) pen button: \(a.title).", voice: slot == 101 ? "This is the lower pen button." : "And this is the upper pen button.")
            f.move(to: CGPoint(x: slot == 101 ? 420 : 330, y: 200), 0.7)
            f.add(.press(slot, note: "Press \(ButtonFinder.name(slot))", holds: false)); f.wait(0.25)
            if a.title == "Undo" { f.add(.ink(.undo)) }
            f.wait(1.3); f.add(.release(slot)); f.wait(0.5)
        }
        return Lesson(id: "pen", title: "The Pen", symbol: "pencil.tip", film: f, content: { p in
            let tapped = p.time >= p.film.time(of: "tap") ?? .infinity
            return AnyView(ZStack(alignment: .topLeading) {
                Desk()
                Text(tapped ? "Clicked" : "Click me").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 110, height: 38)
                    .background(tapped ? Color.green : .blue, in: RoundedRectangle(cornerRadius: 9)).offset(x: 600, y: 94)
                if let s = p.pressed, s.slot > 100 {
                    Text(b.here.penButtons[s.slot - 101].title).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 10))
                        .offset(x: p.pen.x + 22, y: p.pen.y + 24)
                }
            })
        }, attempt: .tap, attemptText: "Tap in this window with the pen.")
    }

    private static func buttons(_ b: ButtonFinder) -> Lesson {
        let taps = b.here.tabletButtons
        let undo = taps.firstIndex { $0.title == "Undo" }, slot = undo ?? taps.firstIndex { $0 != .none } ?? 0
        var f = Film()
        f.add(.ink(.black))
        f.say("The 12 buttons on the tablet do the things that you do most.")
        f.draw(1.6, loops(130, 210, width: 260, height: 46)); f.draw(1.2, loops(130, 300, width: 180, height: 46, count: 4)); f.wait(0.4)
        f.say("Press one. Its name comes up at the bottom of the screen.")
        f.wait(0.4); f.press(slot, "Press \(ButtonFinder.name(slot))"); f.add(.hint(slot, taps[slot], everywhere))
        if undo != nil { f.add(.ink(.undo)) }
        f.wait(2.4)
        f.say("To see all buttons, point at the pen icon in the menu bar.")
        f.move(to: Desk.icon, 1.2); f.wait(0.2); f.add(.mark("map")); f.wait(4)
        let set = G12Core.Settings.ButtonSet(penButtons: b.here.penButtons, tabletButtons: taps, holdButtons: b.here.holdButtons)
        return Lesson(id: "buttons", title: "Tablet Buttons", symbol: "button.programmable", film: f, above: { p in
            AnyView(ZStack(alignment: .topLeading) {
                if p.time >= p.film.time(of: "map") ?? .infinity { MapCard(icon: nil, app: "Your buttons", group: everywhere, problem: nil, set: set, pressed: []).offset(x: 175, y: 38) }
            })
        }, attempt: .button, attemptText: "Press any button on the tablet.")
    }

    private static func apps(_ s: G12Core.Settings) -> Lesson {
        // Up to four groups, then all other apps.
        let groups: [(name: String, app: String, icon: NSImage?, set: G12Core.Settings.ButtonSet)] = (s.profiles.prefix(4).map(Optional.some) + [nil]).map { p in
            let app = p?.apps.first { Model.appName($0) != nil }, r = s.resolved(for: p?.apps.first)
            let icon = app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.map { NSWorkspace.shared.icon(forFile: $0.path) }
            return (p?.name ?? everywhere, app.flatMap(Model.appName) ?? p.map { "\($0.name) apps" } ?? "Any app", icon,
                    .init(penButtons: r.penButtons, tabletButtons: r.tabletButtons, holdButtons: r.holdButtons))
        }
        var f = Film()
        f.say("The buttons change with the app. When you go to another app, you get its buttons.")
        for i in groups.indices {
            f.add(.mark("group \(i)")); f.wait(2.3)
            if i == groups.count - 2 { f.say("Change them in Settings, Buttons: use a preset, or record your own shortcut.") }
        }
        f.wait(1.5)
        return Lesson(id: "apps", title: "App Buttons", symbol: "square.grid.2x2", film: f, wide: { p in
            let i = groups.indices.last { p.time >= p.film.time(of: "group \($0)") ?? .infinity } ?? 0, g = groups[i]
            return AnyView(VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(groups.indices, id: \.self) { n in
                        Text(groups[n].name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(n == i ? 1 : 0.55)).lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(n == i ? Color.accentColor : Color(white: 0.16), in: Capsule())
                    }
                }
                MapCard(icon: g.icon, app: g.app, group: g.name, problem: nil, set: g.set, pressed: [])
            }.padding(.top, 8))
        })
    }

    private static func fine(_ b: ButtonFinder) -> Lesson {
        // Without a button for it, the lesson still shows the standard one, and says how to get it.
        let own = b.find(.fineArea), place = own ?? .init(slot: 7, holds: true), tap = place.slot < 100 ? b.here.tabletButtons[place.slot] : .none
        let start = CGPoint(x: 400, y: 415), big = loops(110, 170, width: 420, height: 110)
        var f = Film()
        f.add(.ink(.black))
        if place.holds, own != nil {
            f.say("Some buttons have two actions. A short press on \(place.name): \(tap.title).", voice: "Some buttons have two actions. This is the short press.")
            f.wait(0.8); f.press(place.slot, "Press \(place.name)"); f.add(.hint(place.slot, tap, everywhere)); f.wait(2.2)
        }
        f.say("Now look at normal writing: a big hand movement makes big letters.")
        f.draw(2.4, big); f.wait(0.6); f.move(to: start, 0.6)
        if own == nil { f.say("Fine Writing: first give it to a button in Settings, Buttons.") }
        else { f.say("\(place.order): Fine Writing. The tablet now covers only the blue box.", voice: "\(place.spoken) for Fine Writing. The tablet now covers only the blue box.") }
        f.hold(place.slot, place.order) { f in
            f.wait(0.3); if place.slot < 100 { f.add(.hint(place.slot, .fineArea, everywhere)) }
            f.add(.fine(true)); f.wait(2)
            f.say("The same hand movement now makes small, neat letters.")
            f.draw(2.6) { u in let p = big(u); return CGPoint(x: start.x + (p.x - start.x) * 0.35, y: start.y + (p.y - start.y) * 0.35) }
            f.wait(1.2); f.move(to: start, 0.5); f.add(.fine(false))
        }
        f.wait(1.2)
        return Lesson(id: "fine", title: "Hold for More", symbol: "hand.tap", film: f, content: { _ in AnyView(Desk(lines: false)) },
                      attempt: own == nil ? nil : .fine, attemptText: "\(place.order), and move the pen.")
    }

    private static func draw(_ b: ButtonFinder) -> Lesson {
        let own = b.find(.drawOnScreen), place = own ?? .init(slot: 1, holds: true)
        let blue = ButtonFinder.whileDrawing(.ink(.blue)), undo = ButtonFinder.whileDrawing(.ink(.undo)), done = ButtonFinder.whileDrawing(.drawOnScreen)
        var f = Film()
        if own == nil { f.say("Draw on top of any app. First give “Draw on Screen” to a button in Settings, Buttons.") }
        else { f.say("Draw on top of any app. \(place.order).", voice: "Draw on top of any app. \(place.spoken).") }
        f.wait(1); f.hold(place.slot, place.order) { f in f.wait(0.3); f.add(.drawing(true)); if place.slot < 100 { f.add(.hint(place.slot, .drawOnScreen, everywhere)) }; f.wait(0.7) }
        f.wait(0.5); f.say("The colored frame shows that drawing is on. The app below does not feel the pen.")
        f.draw(1.6, roughCircle(CGPoint(x: 612, y: 250), 62, 125)); f.wait(1.2)
        f.say("The tablet buttons are now drawing tools: colors, marker, eraser, width.")
        f.press(blue.slot, "Press \(blue.name)"); f.add(.ink(.blue)); f.add(.hint(blue.slot, .ink(.blue), drawingGroup)); f.wait(0.5)
        f.draw(0.8, shaky(CGPoint(x: 110, y: 142), CGPoint(x: 360, y: 140))); f.draw(0.7, shaky(CGPoint(x: 110, y: 330), CGPoint(x: 380, y: 215), by: 14)); f.wait(0.5)
        f.say("A mistake? For Undo, \(undo.order.lowercased())."); f.wait(0.5)
        f.press(undo.slot, "Press \(undo.name)"); f.add(.ink(.undo)); f.add(.hint(undo.slot, .ink(.undo), drawingGroup)); f.wait(2)
        f.say("When you are done, \(done.order.lowercased()). The drawing goes away."); f.wait(0.7)
        f.press(done.slot, "Press \(done.name)"); f.add(.drawing(false)); f.wait(2.2)
        return Lesson(id: "draw", title: "Draw on the Screen", symbol: "scribble.variable", film: f, attempt: own == nil ? nil : .draw,
                      attemptText: "\(place.order), draw something, then press \(done.name) to end.")
    }

    private static func straight(_ b: ButtonFinder) -> Lesson {
        let place = ButtonFinder.whileDrawing(.straightLine)
        let groups = b.settings.profiles.filter { p in b.settings.resolved(for: p.apps.first).holdButtons[place.slot] == .straightLine && !p.apps.isEmpty }.map(\.name)
        var f = Film()
        f.add(.drawing(true)); f.say("A line by hand is never quite straight.")
        f.draw(1.5, shaky(CGPoint(x: 120, y: 170), CGPoint(x: 660, y: 170), by: 11)); f.wait(0.8)
        f.say("While you draw on the screen, hold \(place.name). Each stroke becomes a straight line."); f.move(to: CGPoint(x: 120, y: 280), 0.7)
        f.hold(place.slot, "Hold \(place.name)") { f in
            f.wait(0.3); f.add(.hint(place.slot, .straightLine, drawingGroup)); f.add(.straight(true)); f.wait(0.8)
            f.draw(1.7, shaky(CGPoint(x: 120, y: 270), CGPoint(x: 660, y: 270), by: 11)); f.wait(0.6)
            f.draw(1.3, shaky(CGPoint(x: 120, y: 420), CGPoint(x: 520, y: 330), by: 9)); f.wait(0.4)
            f.add(.straight(false))
        }
        if !groups.isEmpty { f.say("It also works in these app groups: \(groups.joined(separator: ", ")).", voice: "It also works in the app groups shown here.") }
        f.wait(2.4)
        return Lesson(id: "straight", title: "Straight Lines", symbol: "line.diagonal", film: f, content: { _ in AnyView(Desk(lines: false)) }, attempt: .straight,
                      attemptText: "Start drawing, hold \(place.name), and write a line.")
    }

    private static let wheel: Lesson = {
        let center = CGPoint(x: 400, y: 262), name = ButtonFinder.name(102)
        func at(_ r: Double, _ degrees: Double) -> CGPoint { let a = degrees * .pi / 180; return CGPoint(x: center.x + r * sin(a), y: center.y - r * cos(a)) }
        func item(_ g: Int, _ c: InkCommand) -> CGPoint { at(118, Wheel.angle(group: g, item: Wheel.groups[g].items.firstIndex(of: .ink(c)))) }
        func group(_ title: String) -> Int { Wheel.groups.firstIndex { $0.title == title } ?? 0 }
        let color = group("Color"), width = group("Width"), shape = group("Shape")
        var f = Film()
        f.add(.drawing(true)); f.say("The wheel has every tool in one place. It works while you draw on the screen.")
        f.draw(1.3, loops(90, 140, width: 190, height: 46)); f.move(to: center, 0.7)
        f.say("Hold the upper pen button. The pen can stay in the air.")
        f.hold(102, "Hold \(name)") { f in
            f.add(.wheel(true)); f.wait(1.8)
            f.say("Move to a group, then out to an item."); f.move(to: at(50, Wheel.angle(group: color)), 0.6); f.wait(0.9)
            f.move(to: item(color, .green), 0.8); f.wait(0.9)
            f.say("Release the button to choose it."); f.wait(0.6); f.add(.wheel(false))
        }
        f.wait(0.4); f.draw(1.2, loops(90, 250, width: 170, height: 46)); f.wait(0.3); f.move(to: center, 0.7)
        f.say("Wrong group? Go round the inner ring to another one.")
        f.hold(102, "Hold \(name)") { f in
            f.add(.wheel(true)); f.wait(0.5); f.move(to: at(50, 0), 0.4); f.wait(0.6)
            let end = Wheel.angle(group: width) - 360
            f.glide(1.8) { at(50, end * $0) }; f.wait(0.7)
            f.move(to: item(width, .extraThick), 0.7); f.wait(0.7); f.add(.wheel(false))
        }
        f.wait(0.3); f.draw(1.2, loops(90, 370, width: 170, height: 46)); f.wait(0.3); f.move(to: center, 0.7)
        f.say("To choose nothing, go back to the center and release.")
        f.hold(102, "Hold \(name)") { f in
            f.add(.wheel(true)); f.wait(0.4); f.move(to: at(50, Wheel.angle(group: shape)), 0.5); f.wait(0.8); f.move(to: center, 0.6); f.wait(0.8); f.add(.wheel(false))
        }
        f.wait(1.2)
        return Lesson(id: "wheel", title: "The Wheel", symbol: "circle.hexagongrid", film: f, content: { _ in AnyView(Desk(lines: false)) }, attempt: .wheel,
                      attemptText: "Start drawing, hold \(name), and choose a color.")
    }()

    private static let shapes: Lesson = {
        var f = Film()
        f.add(.drawing(true)); f.say("Draw a rough circle. At the end, hold the pen still for a moment.")
        f.wait(0.6); f.draw(1.7, rest: 1.5, snaps: true, roughCircle(CGPoint(x: 220, y: 200), 105, 100)); f.wait(0.8)
        f.say("It becomes clean. This also works for a box…", voice: "It becomes clean. This also works for a box.")
        let a = CGPoint(x: 440, y: 105), b = CGPoint(x: 690, y: 290)
        f.draw(1.9, rest: 1.3, snaps: true, corners([a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y), CGPoint(x: a.x + 6, y: a.y + 8)])); f.wait(0.5)
        f.say("…a line, and an arrow. Draw the arrow in one stroke, with its head last.", voice: "A line, and an arrow. Draw the arrow in one stroke, with its head last.")
        let tip = CGPoint(x: 640, y: 400)
        f.draw(1.8, rest: 1.3, snaps: true) { u in
            let start = CGPoint(x: 140, y: 390)
            if u < 0.7 { return shaky(start, tip, by: 6)(u / 0.7) }
            let v = (u - 0.7) / 0.3, up = CGPoint(x: tip.x - 58, y: tip.y - 36), down = CGPoint(x: tip.x - 58, y: tip.y + 34)
            let (p, q, w) = v < 0.33 ? (tip, up, v / 0.33) : v < 0.66 ? (up, tip, (v - 0.33) / 0.33) : (tip, down, (v - 0.66) / 0.34)
            return CGPoint(x: p.x + (q.x - p.x) * w, y: p.y + (q.y - p.y) * w)
        }
        f.wait(0.6); f.say("Do not hold still, and your drawing stays as it is."); f.wait(2.6)
        return Lesson(id: "shapes", title: "Clean Shapes", symbol: "square.on.circle", film: f, content: { _ in AnyView(Desk(lines: false)) }, attempt: .shape,
                      attemptText: "Start drawing, draw a circle, and hold the pen still at its end.")
    }()

    private static let health: Lesson = {
        var f = Film()
        f.move(to: CGPoint(x: 400, y: 250), 0.1)
        f.say("Does the pen not reach the edge of the screen? Open Settings, Health, and press Calibrate."); f.wait(2.6)
        f.say("Slide the pen slowly along all four edges, then save.")
        let edges = [("Top", CGPoint(x: 6, y: 6), CGPoint(x: 788, y: 6)), ("Right", CGPoint(x: 788, y: 6), CGPoint(x: 788, y: 488)),
                     ("Bottom", CGPoint(x: 788, y: 488), CGPoint(x: 6, y: 488)), ("Left", CGPoint(x: 6, y: 488), CGPoint(x: 6, y: 6))]
        f.move(to: edges[0].1, 0.7)
        for (name, _, to) in edges { f.move(to: to, 1.1); f.add(.mark(name)) }
        f.wait(0.8); f.move(to: CGPoint(x: 400, y: 322), 0.7); f.tap(); f.wait(0.5)
        f.say("Health also shows lost pen data and worn buttons. Pressure and smoothing are in Settings, Pen."); f.wait(3.6)
        return Lesson(id: "health", title: "Calibrate", symbol: "waveform.path.ecg", film: f, content: { p in
            func on(_ m: String) -> Bool { p.time >= (p.film.time(of: m) ?? .infinity) }
            return AnyView(ZStack {
                Desk(page: false)
                VStack(spacing: 20) {
                    Text("Calibration").font(.system(size: 22, weight: .bold))
                    HStack(spacing: 24) {
                        ForEach(edges.map(\.0), id: \.self) { n in
                            Label(n, systemImage: on(n) ? "checkmark.circle.fill" : "circle").font(.system(size: 17, weight: .medium)).foregroundStyle(on(n) ? .green : .secondary)
                        }
                    }
                    Text("Save").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 26).padding(.vertical, 8)
                        .background(on("Left") ? Color.accentColor : Color(white: 0.3), in: RoundedRectangle(cornerRadius: 8))
                }.foregroundStyle(.white).padding(32).frame(width: 500, height: 230).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14)).offset(y: 28)
            })
        })
    }()
}

/// The pretend Mac: a menu bar with the pen icon, and one document.
struct Desk: View {
    /// The place of the pen icon.
    static let icon = CGPoint(x: 643, y: 15)
    var page = true, lines = true, works = true, glow = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 18) {
                Image(systemName: "apple.logo"); Text("App").fontWeight(.bold); Text("File"); Text("Edit"); Text("View")
                Spacer()
                Image(systemName: works ? "pencil.tip.crop.circle" : "pencil.tip.crop.circle.badge.minus").font(.system(size: 17))
                    .background { if glow { Circle().stroke(Color.accentColor, lineWidth: 4).frame(width: 34, height: 34) } }
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41")
            }
            .font(.system(size: 14)).foregroundStyle(.white).padding(.horizontal, 18).frame(width: 800, height: 28).background(.black.opacity(0.45))
            if page { document.offset(x: 60, y: 54) }
        }.frame(width: 800, height: 500, alignment: .topLeading)
    }

    private var document: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.96)).shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            HStack(spacing: 7) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 11, height: 11) } }.padding(12)
            if lines {
                VStack(alignment: .leading, spacing: 17) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.55)).frame(width: 250, height: 18)
                    ForEach([330.0, 310, 340, 290, 325, 180], id: \.self) { w in RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.82)).frame(width: w, height: 9) }
                }.offset(x: 50, y: 60)
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach([(0, 90.0), (1, 130), (2, 200), (3, 110)], id: \.0) { i, h in Rectangle().fill(i == 2 ? Color(red: 0.95, green: 0.6, blue: 0.25) : Color(white: 0.72)).frame(width: 40, height: h) }
                }.frame(height: 200, alignment: .bottom).offset(x: 416, y: 105)
            }
        }.frame(width: 680, height: 410)
    }
}
