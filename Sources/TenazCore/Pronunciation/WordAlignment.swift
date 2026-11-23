import Foundation

/// Word-by-word comparison of a target line with what the recogniser heard (shadowing, read aloud).
/// Normalised token edit alignment (Levenshtein over words), so one dropped word does not shift
/// every later word into "wrong".
public enum WordAlignment {
    public enum Status: String, Codable, Sendable, Equatable {
        /// Heard as written with a usable confidence.
        case matched
        /// Heard as written but the recogniser was unsure (final confidence below `lowConfidence`).
        case unsure
        /// Another word was heard in its place.
        case substituted
        /// Nothing was heard for it.
        case missed
    }

    public struct Word: Codable, Sendable, Equatable {
        /// The target word as shown (with its punctuation).
        public var target: String
        public var heard: String?
        public var status: Status
        public var confidence: Double?
    }

    public struct Result: Codable, Sendable, Equatable {
        public var words: [Word]
        /// Heard words that match nothing in the target.
        public var extra: [String]
        /// 0...1: matched = 1, unsure = 0.5, others 0, over the target words.
        public var score: Double
        /// True when the recogniser gave no confidences (a non-final result): "unsure" is never used then.
        public var confidencesMissing: Bool

        public init(words: [Word], extra: [String], score: Double, confidencesMissing: Bool) {
            self.words = words
            self.extra = extra
            self.score = score
            self.confidencesMissing = confidencesMissing
        }

        public var problemWords: [Word] { words.filter { $0.status != .matched } }
    }

    /// Below this final confidence a word that matched is shown as unsure.
    public static let lowConfidence = 0.5

    /// Lowercased, punctuation stripped (apostrophes kept), digits kept; "don’t" == "don't".
    public static func normalize(_ word: String) -> String {
        let folded = word.lowercased().replacingOccurrences(of: "’", with: "'")
        let kept = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "'" }
        return String(String.UnicodeScalarView(kept)).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
    }

    /// The display words of a line (split on whitespace and dashes between words).
    public static func tokens(_ text: String) -> [String] {
        text.replacingOccurrences(of: "—", with: " ").replacingOccurrences(of: " - ", with: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init).filter { !normalize($0).isEmpty }
    }

    public static func align(target text: String, heard: [SpokenWord]) -> Result {
        let target = tokens(text)
        let t = target.map(normalize)
        let spoken = heard.flatMap { w in tokens(w.text).map { SpokenWord(text: $0, confidence: w.confidence, start: w.start, duration: w.duration) } }
        let h = spoken.map { normalize($0.text) }
        let n = t.count, m = h.count
        // dp[i][j] = edits to align t[0..<i] with h[0..<j]
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = i }
        for j in 0...m { dp[0][j] = j }
        if n > 0, m > 0 {
            for i in 1...n {
                for j in 1...m {
                    let sub = dp[i - 1][j - 1] + (t[i - 1] == h[j - 1] ? 0 : 1)
                    dp[i][j] = min(sub, dp[i - 1][j] + 1, dp[i][j - 1] + 1)
                }
            }
        }
        let missingConf = !spoken.isEmpty && spoken.allSatisfy { $0.confidence <= 0 }
        var words: [Word] = []
        var extra: [String] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0, dp[i][j] == dp[i - 1][j - 1] + (t[i - 1] == h[j - 1] ? 0 : 1) {
                let w = spoken[j - 1]
                if t[i - 1] == h[j - 1] {
                    let unsure = !missingConf && w.confidence < lowConfidence
                    words.append(Word(target: target[i - 1], heard: w.text, status: unsure ? .unsure : .matched,
                                      confidence: missingConf ? nil : w.confidence))
                } else {
                    words.append(Word(target: target[i - 1], heard: w.text, status: .substituted,
                                      confidence: missingConf ? nil : w.confidence))
                }
                i -= 1; j -= 1
            } else if i > 0, dp[i][j] == dp[i - 1][j] + 1 {
                words.append(Word(target: target[i - 1], heard: nil, status: .missed, confidence: nil))
                i -= 1
            } else {
                extra.append(spoken[j - 1].text)
                j -= 1
            }
        }
        words.reverse()
        extra.reverse()
        let points = words.reduce(0.0) { $0 + ($1.status == .matched ? 1 : $1.status == .unsure ? 0.5 : 0) }
        return Result(words: words, extra: extra, score: n == 0 ? 0 : points / Double(n), confidencesMissing: missingConf)
    }

    /// Words per minute from the recogniser's word timings (first start to last end); falls back to
    /// the utterance's reported rate, then to words over the listened duration.
    public static func wordsPerMinute(_ u: SpokenUtterance) -> Double? {
        if let first = u.words.first, let last = u.words.last {
            let span = last.start + last.duration - first.start
            if span > 0.5 { return Double(u.words.count) / span * 60 }
        }
        if let rate = u.speakingRate, rate > 0 { return rate }
        return u.duration > 0.5 && u.wordCount > 0 ? Double(u.wordCount) / u.duration * 60 : nil
    }
}
