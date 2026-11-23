import Foundation

/// Fundamental frequency (F0) from raw mono samples by normalised autocorrelation, and a rough
/// comparison of two intonation contours. Honest by design: it tells rising from falling and a flat
/// line from a moving one; it is not a phonetics lab.
public enum PitchTracker {
    /// One frame's F0 in Hz, or nil when the frame is unvoiced or silent.
    public struct Track: Sendable, Equatable {
        public var hz: [Double?]
        /// Seconds between frames.
        public var hop: Double

        public init(hz: [Double?], hop: Double) {
            self.hz = hz
            self.hop = hop
        }

        public var voiced: [Double] { hz.compactMap { $0 } }
    }

    public static let minHz = 70.0
    public static let maxHz = 400.0

    /// Frames of 40 ms every 10 ms. A frame is voiced when its RMS is above 10 % of the loudest
    /// frame's and the best normalised autocorrelation peak is at least 0.5.
    public static func track(_ samples: [Float], sampleRate: Double) -> Track {
        let frame = Int(sampleRate * 0.04), hop = Int(sampleRate * 0.01)
        guard frame > 0, hop > 0, samples.count >= frame else { return Track(hz: [], hop: 0.01) }
        let minLag = Int(sampleRate / maxHz), maxLag = min(frame - 1, Int(sampleRate / minHz))
        var starts: [Int] = []
        var s = 0
        while s + frame <= samples.count { starts.append(s); s += hop }
        let rms: [Double] = starts.map { start in
            var sum = 0.0
            for k in start ..< start + frame { sum += Double(samples[k]) * Double(samples[k]) }
            return (sum / Double(frame)).squareRoot()
        }
        let loud = rms.max() ?? 0
        var hz: [Double?] = []
        hz.reserveCapacity(starts.count)
        for (index, start) in starts.enumerated() {
            guard loud > 0, rms[index] >= loud * 0.1, rms[index] > 1e-4 else { hz.append(nil); continue }
            var mean = 0.0
            for k in start ..< start + frame { mean += Double(samples[k]) }
            mean /= Double(frame)
            var energy = 0.0
            for k in start ..< start + frame { let v = Double(samples[k]) - mean; energy += v * v }
            var bestLag = 0, best = 0.0
            if minLag < maxLag {
                for lag in minLag...maxLag {
                    var acc = 0.0, e1 = 0.0, e2 = 0.0
                    for k in start ..< start + frame - lag {
                        let a = Double(samples[k]) - mean, b = Double(samples[k + lag]) - mean
                        acc += a * b; e1 += a * a; e2 += b * b
                    }
                    let r = acc / max((e1 * e2).squareRoot(), 1e-12)
                    if r > best { best = r; bestLag = lag }
                }
            }
            guard energy > 0, best >= 0.5, bestLag > 0 else { hz.append(nil); continue }
            // Prefer the shortest lag that is nearly as good (avoids octave-down errors).
            var lag = bestLag
            for divisor in [4, 3, 2] where bestLag / divisor >= minLag {
                let l = bestLag / divisor
                if correlation(samples, start, frame, l, mean) >= best * 0.9 { lag = l; break }
            }
            hz.append(sampleRate / Double(lag))
        }
        return Track(hz: hz, hop: Double(hop) / sampleRate)
    }

    private static func correlation(_ x: [Float], _ start: Int, _ frame: Int, _ lag: Int, _ mean: Double) -> Double {
        var acc = 0.0, e1 = 0.0, e2 = 0.0
        for k in start ..< start + frame - lag {
            let a = Double(x[k]) - mean, b = Double(x[k + lag]) - mean
            acc += a * b; e1 += a * a; e2 += b * b
        }
        return acc / max((e1 * e2).squareRoot(), 1e-12)
    }

    /// The voiced part of a track as semitones around its own median, resampled to `points` values
    /// over time (so a deep and a high voice, or a slow and a fast reading, compare). Gaps are bridged.
    /// nil when fewer than 8 frames are voiced.
    public static func contour(_ track: Track, points: Int = 24) -> [Double]? {
        contour(values: track.hz, points: points)
    }

    /// Same, from any per-frame pitch values (e.g. the recogniser's voice analytics), nil = unvoiced.
    public static func contour(values: [Double?], points: Int = 24) -> [Double]? {
        guard let first = values.firstIndex(where: { $0 != nil }), let last = values.lastIndex(where: { $0 != nil }) else { return nil }
        let span = Array(values[first...last])
        let voiced = span.compactMap { $0 }.filter { $0 > 0 }
        guard voiced.count >= 8, points >= 2 else { return nil }
        let median = voiced.sorted()[voiced.count / 2]
        // Fill gaps with the last voiced value.
        var filled: [Double] = []
        var lastValue = voiced[0]
        for v in span {
            if let v, v > 0 { lastValue = v }
            filled.append(12 * log2(lastValue / median))
        }
        // Light smoothing (median of 5) to drop single-frame octave jumps.
        let smoothed = filled.indices.map { i -> Double in
            let window = filled[max(0, i - 2)...min(filled.count - 1, i + 2)].sorted()
            return window[window.count / 2]
        }
        return (0 ..< points).map { p in
            let x = Double(p) / Double(points - 1) * Double(smoothed.count - 1)
            let lo = Int(x), hi = min(lo + 1, smoothed.count - 1)
            return smoothed[lo] + (smoothed[hi] - smoothed[lo]) * (x - Double(lo))
        }
    }

    /// Tune of a line's end, from the last quarter of a contour.
    public enum Ending: String, Codable, Sendable { case rise, fall, level }

    public static func ending(_ contour: [Double]) -> Ending {
        guard contour.count >= 4 else { return .level }
        let q = max(2, contour.count / 5)
        func mean(_ s: ArraySlice<Double>) -> Double { s.reduce(0, +) / Double(s.count) }
        let tail = mean(contour.suffix(q))
        let before = mean(contour.dropLast(q).suffix(q))
        let d = tail - before
        return d > 1 ? .rise : d < -1 ? .fall : .level
    }

    /// A model contour drawn from a tune when no model audio is available (rise, fall, or rise then fall).
    public static func template(_ tune: Ending, points: Int = 24) -> [Double] {
        (0 ..< points).map { p in
            let x = Double(p) / Double(points - 1)
            switch tune {
            case .fall: return x < 0.6 ? 1 + x : 1.6 - (x - 0.6) * 12
            case .rise: return x < 0.7 ? -x : -0.7 + (x - 0.7) * 16
            case .level: return 0
            }
        }
    }

    public struct Comparison: Codable, Sendable, Equatable {
        /// Pearson correlation of the two shapes, -1...1.
        public var shape: Double
        /// Semitone range (max - min) of each.
        public var learnerRange: Double
        public var modelRange: Double
        public var learnerEnding: Ending
        public var modelEnding: Ending
        /// 0...1: half the end of the line (did it go the same way), a third the shape, the rest the range.
        public var score: Double
    }

    public static func compare(learner: [Double], model: [Double]) -> Comparison {
        let n = min(learner.count, model.count)
        let a = Array(learner.prefix(n)), b = Array(model.prefix(n))
        let shape = pearson(a, b)
        let lr = (a.max() ?? 0) - (a.min() ?? 0), mr = (b.max() ?? 0) - (b.min() ?? 0)
        let le = ending(a), me = ending(b)
        let endPoints = le == me ? 1.0 : (le == .level || me == .level) ? 0.4 : 0
        let rangeRatio = mr > 0 ? min(lr, mr) / max(lr, mr) : (lr < 2 ? 1 : 0.3)
        let score = 0.5 * endPoints + (1.0 / 3.0) * max(0, shape) + (1.0 / 6.0) * rangeRatio
        return Comparison(shape: shape, learnerRange: lr, modelRange: mr, learnerEnding: le, modelEnding: me,
                          score: min(1, max(0, score)))
    }

    static func pearson(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, a.count > 1 else { return 0 }
        let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
        var num = 0.0, da = 0.0, db = 0.0
        for i in a.indices { num += (a[i] - ma) * (b[i] - mb); da += (a[i] - ma) * (a[i] - ma); db += (b[i] - mb) * (b[i] - mb) }
        guard da > 1e-9, db > 1e-9 else { return 0 }
        return num / (da * db).squareRoot()
    }

    /// The recogniser's voice-analytics pitch is a log-normalised value per frame, not Hz; turn it into
    /// a track of relative values (exp keeps it positive), treating exact zeros as unvoiced.
    public static func analyticsTrack(_ pitch: [Double], frame: Double) -> Track {
        Track(hz: pitch.map { $0 == 0 ? nil : exp($0) * 100 }, hop: frame > 0 ? frame : 0.01)
    }
}
