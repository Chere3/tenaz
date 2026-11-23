import AVFoundation
import TenazCore

/// Mono samples of an audio file, decimated to about 16 kHz, for pitch analysis of a model line.
enum AudioSamples {
    /// Reads and analyses off the main actor. nil when the file cannot be read.
    @concurrent
    static func contour(of url: URL) async -> [Double]? {
        guard let (samples, rate) = read(url) else { return nil }
        return PitchTracker.contour(PitchTracker.track(samples, sampleRate: rate))
    }

    /// Pitch contour of in-memory samples (the learner's take), off the main actor.
    @concurrent
    static func contour(of samples: [Float], rate: Double) async -> [Double]? {
        let (s, r) = decimate(samples, rate: rate)
        return PitchTracker.contour(PitchTracker.track(s, sampleRate: r))
    }

    nonisolated static func read(_ url: URL) -> ([Float], Double)? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData else { return nil }
        let n = Int(buffer.frameLength), count = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for c in 0 ..< count {
            let ch = channels[c]
            for i in 0 ..< n { mono[i] += ch[i] / Float(count) }
        }
        return decimate(mono, rate: buffer.format.sampleRate)
    }

    /// Averages blocks of samples down to at most 16 kHz (pitch lives under 400 Hz).
    nonisolated static func decimate(_ samples: [Float], rate: Double) -> ([Float], Double) {
        let factor = max(1, Int(rate / 16000))
        guard factor > 1 else { return (samples, rate) }
        var out = [Float]()
        out.reserveCapacity(samples.count / factor)
        var i = 0
        while i + factor <= samples.count {
            var sum: Float = 0
            for k in i ..< i + factor { sum += samples[k] }
            out.append(sum / Float(factor))
            i += factor
        }
        return (out, rate / Double(factor))
    }
}
