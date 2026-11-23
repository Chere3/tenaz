import AVFoundation
import Foundation
import Observation
import TenazCore

/// Tena speaking arbitrary text out loud (docs/design/practice.md §4): live Kokoro through
/// `KokoroHelper`, sentence by sentence, falling back to the best installed system voice whenever the
/// helper is not ready (no model, no uv, still starting) or a sentence is late. Cancellable: `stop()`
/// cuts the audio at once and makes the pending `say` return false (barge-in).
@MainActor
protocol TenaVoicing: AnyObject {
    /// "neural voice" / "system voice" / nil when silent, for a small caption.
    var label: String? { get }
    var isSpeaking: Bool { get }
    /// Starts the helper early (call on entering Practice) so the first reply is not a cold start.
    func prepare()
    /// Speaks the text; true when it played to the end, false when stopped or nothing could play.
    /// `voice` is a Kokoro voice id (`VoiceCast` pools, default Tena = "af_heart").
    func say(_ text: String, voice: String?) async -> Bool
    func stop()
}

extension TenaVoicing {
    func say(_ text: String) async -> Bool { await say(text, voice: nil) }
}

@Observable
final class TenaVoice: TenaVoicing {
    static let tena = "af_heart"
    /// A sentence not synthesised within this falls back to the system voice (measured: 0.5-1.2 s each).
    static let sentenceDeadline: Duration = .seconds(4)

    private(set) var isSpeaking = false
    @ObservationIgnored private let helper: KokoroHelper
    @ObservationIgnored private let system = SystemSpeaker()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var playback: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let delegate = PlayerDelegate()

    init(helper: KokoroHelper = KokoroHelper()) {
        self.helper = helper
        delegate.done = { [weak self] ok in self?.played(ok) }
    }

    var label: String? { helper.state == .ready ? "neural voice" : "system voice" }

    func prepare() { helper.start() }

    func say(_ text: String, voice: String?) async -> Bool {
        stop()
        generation += 1
        let mine = generation
        let chunks = SentenceChunker.chunks(text)
        guard !chunks.isEmpty else { return true }
        isSpeaking = true
        defer { if generation == mine { isSpeaking = false } }
        helper.start()
        let voice = voice ?? Self.tena
        // Ask for every sentence up front; the helper renders them in order while earlier ones play.
        let pending = chunks.map { chunk in
            Task { await helper.synthesize(chunk, voice: voice, deadline: Self.sentenceDeadline) }
        }
        defer { pending.forEach { $0.cancel() } }
        for (index, chunk) in chunks.enumerated() {
            guard generation == mine else { return false }
            let ok: Bool
            if let url = await pending[index].value, generation == mine {
                ok = await play(url)
            } else {
                guard generation == mine else { return false }
                ok = await system.speak([SpeechLine(text: chunk, voice: "female", speaker: "tena")])
            }
            guard ok, generation == mine else { return false }
        }
        return true
    }

    func stop() {
        generation += 1
        system.stop()
        player?.stop()
        player = nil
        played(false)
        isSpeaking = false
    }

    private func play(_ url: URL) async -> Bool {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return false }
        p.delegate = delegate
        player = p
        return await withCheckedContinuation { cont in
            playback = cont
            if !p.play() { played(false) }
        }
    }

    private func played(_ ok: Bool) {
        playback?.resume(returning: ok)
        playback = nil
    }
}

private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var done: ((Bool) -> Void)?

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.done?(flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor in self.done?(false) }
    }
}

/// For automation: reports success at once, plays nothing.
final class SilentTenaVoice: TenaVoicing {
    var label: String? { nil }
    var isSpeaking: Bool { false }
    private(set) var said: [String] = []
    func prepare() {}
    func say(_ text: String, voice: String?) async -> Bool {
        said.append(text)
        return true
    }
    func stop() {}
}
