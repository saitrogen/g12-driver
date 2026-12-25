import AVFoundation

/// One spoken sentence. The table is in VoiceClips.swift, made by tools/voice.sh.
struct VoiceClip: Equatable {
    let file: String, seconds: Double

    /// In the app, or in the project folder when the developer runs it from there.
    var url: URL? {
        [Bundle.main.resourceURL, URL(filePath: "Resources", directoryHint: .isDirectory)].compactMap { $0?.appending(path: "Voice/\(file)") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
}

/// Speaks the sentences of a film at their times. Nothing runs after `stop`.
@MainActor
final class Narrator {
    /// 0 in tests.
    static var volume: Float = 1
    private(set) var player: AVAudioPlayer?
    private var work: Task<Void, Never>?

    func play(_ film: Film, from t: Double) {
        stop()
        let began = Date()
        work = Task { [weak self] in
            for s in film.speech where s.at + s.clip.seconds > t {
                let wait = s.at - t - Date().timeIntervalSince(began)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                self?.start(s.clip, from: max(t + Date().timeIntervalSince(began) - s.at, 0))
            }
        }
    }
    func say(_ c: VoiceClip) { stop(); start(c, from: 0) }
    func stop() { work?.cancel(); work = nil; player?.stop(); player = nil }

    private func start(_ c: VoiceClip, from place: Double) {
        player?.stop()
        player = c.url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.volume = Self.volume; player?.currentTime = place; player?.play()
    }
}
