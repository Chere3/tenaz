import AVFoundation
import TenazCore

/// The native model line: a pre-rendered Kokoro file from the listening cache when one exists (the
/// same file the exams play), otherwise Tena's live voice (`env.voice`, Kokoro or the system voice).
/// After a live line it can find the WAV Kokoro rendered, so the drill can measure the model's pitch.
@MainActor
final class ModelPlayer {
    private let voice: any TenaVoicing
    private let cache: URL
    private var player: AVAudioPlayer?
    private var finished: CheckedContinuation<Void, Never>?
    private let delegate = ModelPlayerDelegate()

    init(voice: any TenaVoicing, cache: URL) {
        self.voice = voice
        self.cache = cache
        delegate.done = { [weak self] in self?.resume() }
    }

    /// The pre-rendered file of a listening line, or nil.
    func preRendered(_ text: String, voice gender: String?) -> URL? {
        NeuralSpeaker.files(for: [SpeechLine(text: text, voice: gender)], in: cache)?.first
    }

    /// The live WAV of a one-sentence line Tena has spoken, when Kokoro rendered it.
    func liveFile(_ text: String) -> URL? {
        let url = cache.appendingPathComponent("live", isDirectory: true)
            .appendingPathComponent(LiveAudioKey.fileName(text: text, voice: TenaVoice.tena))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Plays the line to the end (or until `stop`).
    func play(_ text: String, voice gender: String? = nil) async {
        stop()
        if let url = preRendered(text, voice: gender), let p = try? AVAudioPlayer(contentsOf: url) {
            p.delegate = delegate
            player = p
            await withCheckedContinuation { cont in
                finished = cont
                if !p.play() { resume() }
            }
            return
        }
        _ = await voice.say(text)
    }

    func stop() {
        voice.stop()
        player?.stop()
        player = nil
        resume()
    }

    private func resume() {
        finished?.resume()
        finished = nil
    }
}

private final class ModelPlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var done: (() -> Void)?

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.done?() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor in self.done?() }
    }
}
