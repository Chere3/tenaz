import Foundation

/// Local judges for the drills (no Claude): what counts as right, and what is evidence of an error.
public enum PronunciationJudge {
    public enum PairVerdict: String, Codable, Sendable, Equatable {
        /// The recogniser returned the intended word.
        case intended
        /// It returned the other word of the pair: the contrast was merged. The only evidence of an error.
        case heardPair
        /// Something else or nothing: ask again, record nothing.
        case unclear
    }

    /// Say-the-word: compares every recognised token (and the whole phrase) with both words.
    public static func pair(_ pair: MinimalPair, intendedFirst: Bool, heard: String) -> PairVerdict {
        let tokens = WordAlignment.tokens(heard).map(WordAlignment.normalize)
        let whole = tokens.joined(separator: " ")
        func matches(_ list: [String]) -> Bool {
            list.map(WordAlignment.normalize).contains { $0 == whole || tokens.contains($0) }
        }
        let intended = matches(pair.accepted(intendedFirst)), other = matches(pair.accepted(!intendedFirst))
        if intended, !other { return .intended }
        if other, !intended { return .heardPair }
        return .unclear
    }

    /// Where the voice was highest inside the word, as a share 0...1 of its length (from a pitch
    /// contour of the word alone), mapped to a syllable index. Rough: stress is also loudness and length.
    public static func stressedSyllable(contour: [Double], syllables: Int) -> Int? {
        guard syllables > 1, contour.count >= syllables, let peak = contour.indices.max(by: { contour[$0] < contour[$1] }) else { return nil }
        let share = Double(peak) / Double(max(1, contour.count - 1))
        return min(syllables - 1, Int(share * Double(syllables)))
    }

    /// Read-aloud pace band for a B2 learner reading aloud (natural read speech is about 130-170 wpm).
    public static func pace(_ wpm: Double) -> String {
        switch wpm {
        case ..<90: "slow, take it a little faster"
        case ..<120: "steady"
        case ..<175: "natural"
        default: "fast, slow down a little"
        }
    }
}

/// One attempt as stored in `practice_session.detail` (format owned by Pronunciation).
public struct PronunciationAttempt: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case shadow, pairListen, pairSay, readAloud, stressChoose, stressSay, intonation }

    public var kind: Kind
    public var target: String
    /// What was heard (spoken) or chosen (choice); "" when nothing.
    public var heard: String
    /// Whether the learner spoke (vs chose or typed). Only spoken attempts score pronunciation.
    public var spoken: Bool
    /// 0...1 for this attempt, nil when it says nothing about pronunciation (unclear, a choice).
    public var score: Double?
    public var correct: Bool?
    /// Words to feed the error ledger: target → heard ("" when missed).
    public var misses: [Miss]
    public var wpm: Double?
    public var note: String?

    public struct Miss: Codable, Sendable, Equatable {
        public var word: String
        public var heard: String
        /// The contrast or reason, e.g. "/ɪ/ – /iː/" or "not heard".
        public var reason: String
        public init(word: String, heard: String, reason: String) {
            self.word = word
            self.heard = heard
            self.reason = reason
        }
    }

    public init(kind: Kind, target: String, heard: String, spoken: Bool, score: Double? = nil, correct: Bool? = nil,
                misses: [Miss] = [], wpm: Double? = nil, note: String? = nil) {
        self.kind = kind
        self.target = target
        self.heard = heard
        self.spoken = spoken
        self.score = score
        self.correct = correct
        self.misses = misses
        self.wpm = wpm
        self.note = note
    }

    /// Shadowing / read-aloud misses from an alignment: missed and substituted words (never "unsure").
    public static func misses(from r: WordAlignment.Result) -> [Miss] {
        r.words.compactMap { w in
            switch w.status {
            case .missed: Miss(word: WordAlignment.normalize(w.target), heard: "", reason: "not heard")
            case .substituted: Miss(word: WordAlignment.normalize(w.target), heard: WordAlignment.normalize(w.heard ?? ""),
                                    reason: "heard \"\(WordAlignment.normalize(w.heard ?? ""))\"")
            default: nil
            }
        }
    }
}

/// Collects one session's attempts and turns them into the shared `PracticeSessionRecord`.
public struct PronunciationSession: Sendable {
    public let drill: PronunciationDrill
    public let startedAt: Date
    public private(set) var attempts: [PronunciationAttempt] = []

    public init(drill: PronunciationDrill, startedAt: Date) {
        self.drill = drill
        self.startedAt = startedAt
    }

    public mutating func add(_ a: PronunciationAttempt) { attempts.append(a) }

    /// Mean score of the spoken, scored attempts; nil when none were (choice-only or typed sessions).
    public var score: Double? {
        let s = attempts.filter(\.spoken).compactMap(\.score)
        return s.isEmpty ? nil : s.reduce(0, +) / Double(s.count)
    }

    public var misses: [PronunciationAttempt.Miss] { attempts.filter(\.spoken).flatMap(\.misses) }

    public var isEmpty: Bool { attempts.isEmpty }

    /// Choice attempts count as "typed" for the credit kind, so a session with no speaking is `.written`.
    public func record(endedAt: Date) -> PracticeSessionRecord {
        let words = attempts.filter(\.spoken).reduce(0) { $0 + WordAlignment.tokens($1.heard).count }
        let detail = (try? JSONEncoder().encode(attempts)).flatMap { String(data: $0, encoding: .utf8) }
        return PracticeSessionRecord(mode: .pronunciation, kind: drill.rawValue, startedAt: startedAt, endedAt: endedAt,
                                     turns: attempts.count, typedTurns: attempts.filter { !$0.spoken }.count,
                                     learnerWords: words, score: score, detail: detail)
    }
}
