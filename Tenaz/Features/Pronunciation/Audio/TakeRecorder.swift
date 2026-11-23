import AVFoundation
import Synchronization

/// The learner's own take, kept in memory only (never a file): a second input tap that runs while
/// `LiveTranscriber` listens, so the learner can hear themselves against the model and the drill can
/// measure their pitch. Started only after the microphone grant and never in automation. The next take,
/// or leaving the screen, drops it.
@MainActor
final class TakeRecorder {
    private var engine: AVAudioEngine?
    private let store = SampleStore()
    private(set) var sampleRate: Double = 0
    private var player: AVAudioEngine?

    var hasTake: Bool { sampleRate > 0 && store.m.withLock { !$0.isEmpty } }
    var samples: [Float] { store.m.withLock { $0 } }

    /// Starts capturing; false when the input did not start (the drill then uses the recogniser's pitch).
    @discardableResult
    func start() -> Bool {
        stop()
        stopPlayback()
        store.m.withLock { $0.removeAll(keepingCapacity: true) }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return false }
        input.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.tap(store))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return false
        }
        sampleRate = format.sampleRate
        self.engine = engine
        return true
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// Drops the take.
    func discard() {
        stop()
        stopPlayback()
        store.m.withLock { $0.removeAll() }
        sampleRate = 0
    }

    /// Plays the take from memory; returns when it ends (or at once when there is none).
    func play() async {
        stopPlayback()
        let samples = self.samples
        guard sampleRate > 0, !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in buffer.floatChannelData![0].update(from: src.baseAddress!, count: samples.count) }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do { try engine.start() } catch { return }
        player = engine
        node.play()
        await node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack)
        if player === engine { stopPlayback() }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
    }

    private nonisolated static func tap(_ store: SampleStore) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let ch = buffer.floatChannelData else { return }
            let n = Int(buffer.frameLength)
            // Cap at 90 s of audio.
            store.m.withLock { s in
                guard s.count < 48000 * 90 else { return }
                s.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: n))
            }
        }
    }
}

/// The take's samples behind a lock: written by the audio thread, read on the main actor.
nonisolated final class SampleStore: Sendable {
    let m = Mutex<[Float]>([])
}
