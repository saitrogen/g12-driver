import Combine
import SwiftUI
import G12Core

/// Plays the lessons, and sees when the person does the same with the real pen on the page beside the film.
/// Nothing runs while the window is closed, hidden, or at the end of a film.
@MainActor
final class Tutorial: NSObject, ObservableObject, NSWindowDelegate {
    /// What the window shows of the exercise. The pen sends 170 events a second, and most of them change nothing here.
    struct Progress: Equatable { var done = 0, hits: Set<Int> = [], hint: Practice.Hint? }

    @Published private(set) var lessons: [Lesson] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    /// Lessons that the person did with the real pen.
    @Published private(set) var done: Set<String> = []
    /// The person can turn the voice off. The app remembers it.
    @Published var voiceOn = !UserDefaults.standard.bool(forKey: voiceOff) {
        didSet { UserDefaults.standard.set(!voiceOn, forKey: Self.voiceOff); if playing { speak() } else { narrator.stop() } }
    }
    let narrator = Narrator()
    @Published private(set) var practice = Progress()
    private var exercise = Practice([])
    /// The page in the window.
    weak var pad: TestPad.Pad?
    private(set) var settings = G12Core.Settings()
    private(set) weak var model: Model?
    /// What the driver does now, for the next lesson.
    private var drawing = false, sheet = InkSheet(), pressed: Set<Int> = []
    private var playback = FilmPlayback(Film())
    private var base = 0.0, began = Date()
    private var next: Task<Void, Never>?
    private var window: NSWindow?, keys: Any?
    private var pausedByHiding = false, hidden = false
    private static let seen = "tutorialSeen", voiceOff = "tutorialVoiceOff"

    static var wasSeen: Bool { UserDefaults.standard.bool(forKey: seen) }
    var isOpen: Bool { window != nil }
    var lesson: Lesson? { lessons.indices.contains(index) ? lessons[index] : nil }
    var atEnd: Bool { !playing && base >= length }
    var isDone: Bool { lesson.map { !$0.steps.isEmpty && practice.done == $0.steps.count } ?? false }
    private var length: Double { lesson?.film.length ?? 0 }
    /// The person can do the action now. Without a working tablet, the films go on by themselves.
    private var canTry = false

    // MARK: Window

    /// `model` is nil in the preview that runs without the tablet.
    func open(settings: G12Core.Settings, model: Model?) {
        NSApp.activate(ignoringOtherApps: true)
        if let window { window.makeKeyAndOrderFront(nil); return }
        self.settings = settings; self.model = model
        lessons = Lesson.all(for: settings) + [.free]; done = []
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1300, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "G12 Tutorial"; w.isReleasedWhenClosed = false; w.delegate = self
        w.contentMinSize = NSSize(width: 1200, height: 640); w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView: TutorialView(tutorial: self, model: model))
        w.setContentSize(NSSize(width: 1300, height: 700)); w.center()
        window = w; hidden = false
        keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in MainActor.assumeIsolated { self.map { $0.window?.isKeyWindow == true && $0.takes(e) } ?? false } ? nil : e }
        if model != nil { UserDefaults.standard.set(true, forKey: Self.seen) }
        w.makeKeyAndOrderFront(nil)
        go(to: 0, play: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if model?.working == true { saw(.ready) }
        if model?.drawing == true { saw(.drawing(true)) }
    }

    /// Shortcuts from the tablet buttons stay here: "Close Tab" must not close the tutorial. True = no one else gets the key.
    func takes(_ e: NSEvent) -> Bool {
        guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) == SystemEvents.mark else { return false }
        if e.type == .keyDown, !e.isARepeat, e.modifierFlags.contains(.command) {
            let shift = e.modifierFlags.contains(.shift)
            if e.keyCode == 6 { if shift { pad?.redo() } else { pad?.undo() } } else if e.keyCode == 16 { pad?.redo() } // Z, Y
        }
        return true
    }

    func windowWillClose(_ n: Notification) {
        pause(); next?.cancel()
        narrator.stop()
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil; window?.contentView = nil; window = nil; lessons = []; playback = FilmPlayback(Film()); exercise = Practice([]); practice = Progress()
    }
    func windowDidChangeOcclusionState(_ n: Notification) {
        guard let window else { return }
        hidden = !window.occlusionState.contains(.visible)
        if hidden { if playing { pause(); pausedByHiding = true } else { narrator.stop() } }
        else if pausedByHiding { pausedByHiding = false; play() }
    }

    // MARK: Player

    /// The picture at this moment.
    func shot(at now: Date) -> FilmPlayback { playback.seek(to: time(at: now)); return playback }
    func time(at now: Date) -> Double { playing ? min(base + max(now.timeIntervalSince(began), 0), length) : base }
    func play() {
        if base >= length { base = 0 }
        pausedByHiding = false; began = Date(); playing = true
        next?.cancel(); speak()
        next = Task { [weak self, wait = length - base] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.finished() }
        }
    }
    private func speak() { if voiceOn, let film = lesson?.film { narrator.play(film, from: time(at: Date())) } else { narrator.stop() } }
    func pause() { guard playing else { return }; next?.cancel(); narrator.stop(); base = time(at: Date()); playing = false }
    func toggle() { pausedByHiding = false; if playing { pause() } else { play() } }
    func seek(to t: Double) { next?.cancel(); narrator.stop(); playing = false; pausedByHiding = false; base = min(max(t, 0), length); objectWillChange.send() }
    func go(to i: Int, play start: Bool = true) {
        guard lessons.indices.contains(i) else { return }
        next?.cancel(); narrator.stop(); playing = false; pausedByHiding = false; index = i; base = 0
        playback = FilmPlayback(lessons[i].film)
        exercise = Practice(lessons[i].steps.map(\.goal)); practice = Progress()
        // The new exercise must know what the driver does now.
        if canTry { tell(.ready) }
        if drawing { tell(.drawing(true)); tell(.ink(sheet)) }
        if !pressed.isEmpty { tell(.pressed(pressed)) }
        if start, length > 0 { play() }
    }
    func close() { window?.close() }

    private func finished() {
        playing = false; base = length; narrator.stop()
        if canTry { speakStep() } else { goOn(after: 1) }
    }
    /// Only without a working tablet. With one, the person says when.
    private func goOn(after seconds: Double) {
        guard index + 1 < lessons.count, lessons[index + 1].film.length > 0 else { return }
        next?.cancel()
        next = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, let self { self.go(to: self.index + 1) }
        }
    }
    /// The voice reads the step to do now, but never over the film.
    private func speakStep() {
        guard voiceOn, canTry, !playing, !hidden, let l = lesson, l.steps.indices.contains(practice.done),
              let c = VoiceClip.all[l.steps[practice.done].voice] else { return }
        narrator.say(c)
    }

    // MARK: The real pen

    /// The driver tells everything that happens. This only looks; it changes nothing.
    func saw(_ e: Practice.Event) {
        switch e {
        case .ready: canTry = true
        case let .drawing(on): drawing = on; sheet = InkSheet()
        case let .ink(s): sheet = s
        case let .pressed(p): pressed = p
        default: break
        }
        guard isOpen else { return }
        switch e {
        // The person begins, so the film waits.
        case .drawing(true): pause()
        case let .pressed(p) where p.contains(where: { $0 < 100 }): pause()
        default: break
        }
        tell(e)
    }
    func tabletIsGone() { canTry = false }

    /// A point on the page, from the pen or the mouse. The mouse only draws.
    func touched(_ phase: Practice.Phase, _ p: CGPoint, pressure: Double, isPen: Bool) {
        guard isOpen else { return }
        if phase == .down { pause() }
        if isPen { tell(.pen(phase, p, pressure: pressure)) }
    }

    private func tell(_ e: Practice.Event) {
        guard let l = lesson, exercise.goal != nil else { return }
        exercise.origin = pad?.origin ?? exercise.origin
        exercise.saw(e, at: ProcessInfo.processInfo.systemUptime)
        let new = Progress(done: exercise.done, hits: exercise.hits, hint: exercise.hint)
        guard new != practice else { return }
        let ticked = new.done > practice.done
        practice = new
        guard ticked else { return }
        if exercise.goal == nil { done.insert(l.id); narrator.stop() } else { speakStep() }
    }
}

struct TutorialView: View {
    @ObservedObject var tutorial: Tutorial
    let model: Model?
    @StateObject private var look = PracticePage.Look()

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: 58)
            HStack(spacing: 16) {
                if let l = tutorial.lesson {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(l.title).font(.title2.weight(.semibold)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                        if l.film.length > 0 { film.aspectRatio(FilmStage.size.width / FilmStage.size.height, contentMode: .fit); controls }
                        steps(l)
                        Spacer(minLength: 0)
                        bottom
                    }.frame(minWidth: 500)
                    PracticePage(tutorial: tutorial, lesson: l, set: ButtonFinder(tutorial.settings).here, look: look).frame(minWidth: PracticePlan.size.width, minHeight: PracticePlan.size.height)
                        .layoutPriority(1).frame(maxWidth: l.film.length > 0 ? 760 : .infinity)
                }
            }.padding(16)
        }
        .background(Color(white: 0.11)).environment(\.colorScheme, .dark)
    }

    private var list: some View {
        VStack(spacing: 4) {
            ForEach(Array(tutorial.lessons.enumerated()), id: \.element.id) { i, l in
                let done = tutorial.done.contains(l.id)
                Button { tutorial.go(to: i) } label: {
                    Image(systemName: l.symbol).font(.system(size: 16)).frame(width: 42, height: 40)
                        .overlay(alignment: .bottomTrailing) { if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.white, .green) } }
                        .background(i == tutorial.index ? Color.accentColor.opacity(0.45) : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                }.buttonStyle(.plain).help(l.title).accessibilityLabel(l.title + (done ? ", done" : ""))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14).frame(maxWidth: .infinity).background(Color(white: 0.08))
    }

    // MARK: Steps

    private func steps(_ l: Lesson) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if l.steps.isEmpty { Text(l.id == "free" ? "An empty page, with nothing to check. Write, draw and try every tool." : l.missing ?? "Nothing is checked here. Look at the page at the right.").foregroundStyle(.secondary) }
            ForEach(l.steps.indices, id: \.self) { i in
                let now = i == tutorial.practice.done, done = i < tutorial.practice.done
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: done ? "checkmark.circle.fill" : now ? "circle.inset.filled" : "circle").foregroundStyle(done ? .green : now ? Color.accentColor : .secondary)
                    Text(l.steps[i].text).fontWeight(now ? .semibold : .regular).foregroundStyle(now ? .white : .secondary).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine).accessibilityValue(done ? "Done" : "")
            }
            if let h = tutorial.practice.hint {
                Label(PracticePlan.text(h, start: ButtonFinder(tutorial.settings).find(.drawOnScreen)), systemImage: "lightbulb.fill").foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true)
            } else if tutorial.isDone { Text("You did it.").fontWeight(.semibold).foregroundStyle(.green) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottom: some View {
        HStack(spacing: 12) {
            if let model { TabletState(model: model) }
            Spacer(minLength: 0)
            Button("Back") { tutorial.go(to: tutorial.index - 1) }.disabled(tutorial.index == 0)
            Group {
                if tutorial.index + 1 < tutorial.lessons.count { Button("Next") { tutorial.go(to: tutorial.index + 1) } }
                else { Button("Finish") { tutorial.close() } }
            }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                // Marked when the exercise is done, or when there is none.
                .tint(tutorial.isDone || tutorial.lesson?.steps.isEmpty == true ? Color.accentColor : Color(white: 0.3)).environment(\.controlActiveState, .key)
        }.controlSize(.large)
    }

    private var film: some View {
        GeometryReader { g in
            let k = min(g.size.width / FilmStage.size.width, g.size.height / FilmStage.size.height)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !tutorial.playing)) { now in
                if let l = tutorial.lesson { FilmStage(shot: tutorial.shot(at: now.date), lesson: l) }
            }
            .frame(width: FilmStage.size.width, height: FilmStage.size.height)
            .scaleEffect(k).frame(width: g.size.width, height: g.size.height)
        }
        .background(Color(white: 0.07)).clipShape(RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
        .onTapGesture { tutorial.toggle() }
        .accessibilityElement().accessibilityLabel("Film: \(tutorial.lesson?.title ?? "")")
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button { tutorial.toggle() } label: { Image(systemName: tutorial.playing ? "pause.fill" : tutorial.atEnd ? "arrow.counterclockwise" : "play.fill").frame(width: 18) }
                .keyboardShortcut(.space, modifiers: []).accessibilityLabel(tutorial.playing ? "Pause" : tutorial.atEnd ? "Play again" : "Play")
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !tutorial.playing)) { now in
                Slider(value: Binding(get: { tutorial.time(at: now.date) }, set: { tutorial.seek(to: $0) }), in: 0...max(tutorial.lesson?.film.length ?? 1, 0.1)).accessibilityLabel("Place in the film")
            }
            Button { tutorial.voiceOn.toggle() } label: { Image(systemName: tutorial.voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill").frame(width: 22) }
                .help(tutorial.voiceOn ? "Turn the voice off" : "Turn the voice on").accessibilityLabel(tutorial.voiceOn ? "Turn the voice off" : "Turn the voice on")
        }.controlSize(.large)
    }
}

/// Only something to fix, if there is something.
private struct TabletState: View {
    @ObservedObject var model: Model
    var body: some View { if !model.working { Text(model.status).foregroundStyle(.orange); FixButtons(model: model) } }
}
