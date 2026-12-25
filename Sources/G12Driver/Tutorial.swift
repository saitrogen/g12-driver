import Combine
import SwiftUI
import G12Core

/// Plays the lessons one after the other, and sees when the person does the same with the real pen.
/// Nothing runs while the window is closed, hidden, or at the end of a film.
@MainActor
final class Tutorial: NSObject, ObservableObject, NSWindowDelegate {
    enum Event { case ready, tap, pressed(Set<Int>), guide(Guide), drawing(Bool), ink(InkSheet), wheel(Wheel?) }

    @Published private(set) var lessons: [Lesson] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    /// Lessons that the person did with the real pen.
    @Published private(set) var done: Set<String> = []
    /// The person can turn the voice off. The app remembers it.
    @Published var voiceOn = !UserDefaults.standard.bool(forKey: voiceOff) {
        didSet { UserDefaults.standard.set(!voiceOn, forKey: Self.voiceOff); if playing { speak() } }
    }
    let narrator = Narrator()
    private var playback = FilmPlayback(Film())
    private var base = 0.0, began = Date()
    private var next: Task<Void, Never>?
    private var window: NSWindow?, clicks: Any?
    private var pausedByHiding = false
    private var watcher = AttemptWatcher()
    private static let seen = "tutorialSeen", voiceOff = "tutorialVoiceOff"

    static var wasSeen: Bool { UserDefaults.standard.bool(forKey: seen) }
    var isOpen: Bool { window != nil }
    var lesson: Lesson? { lessons.indices.contains(index) ? lessons[index] : nil }
    var atEnd: Bool { !playing && base >= length }
    private var length: Double { lesson?.film.length ?? 0 }
    /// The person can do the action now. Without a working tablet, the films go on by themselves.
    private var canTry = false

    // MARK: Window

    /// `model` is nil in the preview that runs without the tablet.
    func open(settings: G12Core.Settings, model: Model?) {
        NSApp.activate(ignoringOtherApps: true)
        if let window { window.makeKeyAndOrderFront(nil); return }
        lessons = Lesson.all(for: settings); done = []
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 690), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "G12 Tutorial"; w.isReleasedWhenClosed = false; w.delegate = self
        w.contentMinSize = NSSize(width: 900, height: 570); w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView: TutorialView(tutorial: self, model: model))
        w.setContentSize(NSSize(width: 1120, height: 690)); w.center()
        window = w
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] e in
            if e.subtype == .tabletPoint { MainActor.assumeIsolated { self?.saw(.tap) } }
            return e
        }
        if model != nil { UserDefaults.standard.set(true, forKey: Self.seen) }
        w.makeKeyAndOrderFront(nil)
        go(to: 0, play: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if model?.working == true { saw(.ready) }
    }

    func windowWillClose(_ n: Notification) {
        pause(); next?.cancel()
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil; window?.contentView = nil; window = nil; lessons = []; playback = FilmPlayback(Film()); watcher = AttemptWatcher()
    }
    func windowDidChangeOcclusionState(_ n: Notification) {
        guard let window else { return }
        if !window.occlusionState.contains(.visible) { if playing { pause(); pausedByHiding = true } }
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
        if start { play() }
    }
    func close() { window?.close() }

    private func finished() {
        playing = false; base = length; narrator.stop()
        guard let l = lesson else { return }
        if l.attempt == nil || done.contains(l.id) || !canTry { goOn(after: 1) }
    }
    private func goOn(after seconds: Double) {
        guard index + 1 < lessons.count else { return }
        next?.cancel()
        next = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, let self { self.go(to: self.index + 1) }
        }
    }

    // MARK: The real pen

    /// The driver tells everything that happens. This only looks; it changes nothing.
    func saw(_ e: Event) {
        guard isOpen, let l = lesson else { return }
        if case .ready = e { canTry = true }
        if watcher.saw(e, trying: l.attempt), done.insert(l.id).inserted, atEnd { goOn(after: 1.5) }
    }
    func tabletIsGone() { canTry = false }
}

/// Sees in the driver's events that the person did what the lesson asks.
struct AttemptWatcher {
    private var lastInk: InkSheet?, lastWheel: Wheel?, drew = false

    /// True = this event completes the attempt.
    mutating func saw(_ e: Tutorial.Event, trying a: Lesson.Attempt?) -> Bool {
        defer {
            if case let .ink(s) = e { lastInk = s }
            if case let .wheel(w) = e { lastWheel = w }
            if case .drawing(false) = e { lastInk = nil; drew = false }
        }
        switch (a, e) {
        case (.ready, .ready), (.tap, .tap): return true
        case let (.button, .pressed(s)): return s.contains { $0 < 100 }
        case let (.fine, .guide(g)): return g.area != nil
        case let (.straight, .guide(g)): return g.from != nil
        case let (.draw, .ink(s)): if !s.strokes.isEmpty { drew = true }; return false
        case (.draw, .drawing(false)): return drew
        case (.wheel, .wheel(nil)): return lastWheel?.action != nil
        case let (.shape, .ink(s)):
            // Only a clean shape makes an open freehand stroke shorter.
            guard let new = s.strokes.last, let old = lastInk?.strokes.last, s.shape == nil, new.endedAt == nil, old.endedAt == nil else { return false }
            return s.strokes.count == lastInk?.strokes.count && new.points.count < old.points.count
        default: return false
        }
    }
}

struct TutorialView: View {
    @ObservedObject var tutorial: Tutorial
    let model: Model?

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: 206)
            VStack(spacing: 14) { film; controls; attempt }.padding(18)
        }
        .background(Color(white: 0.11)).environment(\.colorScheme, .dark)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(tutorial.lessons.enumerated()), id: \.element.id) { i, l in
                Button { tutorial.go(to: i) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: l.symbol).frame(width: 20)
                        Text(l.title).lineLimit(1)
                        Spacer(minLength: 0)
                        if tutorial.done.contains(l.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done") }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(i == tutorial.index ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            Button("Close Tutorial") { tutorial.close() }.buttonStyle(.plain).foregroundStyle(.secondary).padding(10)
        }
        .padding(.horizontal, 10).padding(.vertical, 16).background(Color(white: 0.08))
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
            Button("Back") { tutorial.go(to: tutorial.index - 1) }.disabled(tutorial.index == 0)
            if tutorial.index + 1 < tutorial.lessons.count { Button("Next") { tutorial.go(to: tutorial.index + 1) }.keyboardShortcut(.defaultAction) }
            else { Button("Finish") { tutorial.close() }.keyboardShortcut(.defaultAction) }
        }.controlSize(.large)
    }

    @ViewBuilder private var attempt: some View {
        HStack(spacing: 10) {
            if let l = tutorial.lesson {
                let done = tutorial.done.contains(l.id)
                if l.attempt == nil { Text("Watch only. There is nothing to try here.").foregroundStyle(.secondary) } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "hand.draw.fill").foregroundStyle(done ? .green : Color.accentColor).font(.title2)
                    Text(done ? (l.attempt == .ready ? "Your tablet is ready." : "You did it.") : "Your turn:").fontWeight(.semibold)
                    if !done { Text(l.attemptText).lineLimit(1).minimumScaleFactor(0.8) }
                }
            }
            Spacer()
            if let model { TabletState(model: model) }
        }
        .padding(.horizontal, 14).frame(height: 46)
        .background(tutorial.atEnd && tutorial.lesson?.attempt != nil ? Color.accentColor.opacity(0.22) : Color(white: 0.15), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Only something to fix, if there is something.
private struct TabletState: View {
    @ObservedObject var model: Model
    var body: some View { if !model.working { Text(model.status).foregroundStyle(.orange); FixButtons(model: model) } }
}
