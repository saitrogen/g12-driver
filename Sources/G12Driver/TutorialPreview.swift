import SwiftUI
import G12Core

/// For the developer: the tutorial without the driver, so it can run next to the installed app.
/// `--tutorial` opens the window. `--films <folder> <pictures a second> <lesson number>` writes one lesson as pictures (see tools/films.sh).
@MainActor
enum TutorialPreview {
    nonisolated static var isWanted: Bool { CommandLine.arguments.contains { ["--tutorial", "--films", "--voice-lines"].contains($0) } }

    static func run() -> Never {
        let a = CommandLine.arguments, app = NSApplication.shared, settings = Model.load()
        app.setActivationPolicy(.accessory)
        if a.contains("--voice-lines") { voiceLines.forEach { print($0) }; exit(0) }
        if let i = a.firstIndex(of: "--films"), a.count > i + 3, let rate = Double(a[i + 2]), let n = Int(a[i + 3]) {
            let all = Lesson.all(for: settings)
            if all.indices.contains(n - 1) { write(all[n - 1], number: n, to: URL(filePath: a[i + 1]), rate: rate) }
            exit(0)
        }
        let tutorial = Tutorial()
        DispatchQueue.main.async { tutorial.open(settings: settings, model: nil) }
        app.run()
        exit(0)
    }

    /// Settings that together need every sentence: the standard ones, no buttons, and buttons with a short press.
    static var voiceSettings: [G12Core.Settings] {
        var none = G12Core.Settings(), press = G12Core.Settings(), other = G12Core.Settings()
        none.profiles = []; none.tabletButtons = Array(repeating: .none, count: 12); none.holdButtons = none.tabletButtons; none.penButtons = [.none, .none]
        press.tabletButtons[4] = .fineArea; press.tabletButtons[5] = .drawOnScreen
        other.wheel.button = 101
        return [.init(), none, press, other]
    }
    static var voiceLines: [String] {
        var all: [String] = []
        for l in voiceSettings.flatMap({ Lesson.all(for: $0) }) { for t in l.film.speech.map(\.text) + l.film.unspoken + l.steps.map(\.voice) where !all.contains(t) { all.append(t) } }
        return all
    }

    private static func write(_ l: Lesson, number: Int, to folder: URL, rate: Double) {
        let sub = folder.appending(path: String(format: "%02d-%@", number, l.id))
        var shot = FilmPlayback(l.film)
        try? FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        for i in 0...Int(l.film.length * rate) {
            autoreleasepool {
                shot.seek(to: Double(i) / rate)
                let r = ImageRenderer(content: FilmStage(shot: shot, lesson: l)); r.scale = 4 / 3 // 1280 x 720
                guard let c = r.cgImage, let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { return }
                try? d.write(to: sub.appending(path: String(format: "%05d.png", i)))
            }
        }
        // For tools/films.sh: when each clip starts.
        try? l.film.speech.map { "\(Int($0.at * 1000)) \($0.clip.file)\n" }.joined().write(to: sub.appending(path: "voice.txt"), atomically: true, encoding: .utf8)
        print(l.title, String(format: "%.1f s", l.film.length))
    }
}
