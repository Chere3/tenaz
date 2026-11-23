import Foundation

/// One word pair that differs by a single sound a Spanish speaker tends to merge.
public struct MinimalPair: Codable, Sendable, Equatable, Hashable {
    public var a: String
    public var b: String
    /// False when one of the words is too rare or name-like for the recogniser to return: the pair is
    /// then used for listening only, never for "say the word".
    public var sayable: Bool
    /// Other spellings the recogniser may return for each word (homophones of the intended word only).
    public var acceptA: [String]
    public var acceptB: [String]

    enum CodingKeys: String, CodingKey { case a, b, sayable, acceptA, acceptB }

    public init(a: String, b: String, sayable: Bool = true, acceptA: [String] = [], acceptB: [String] = []) {
        self.a = a
        self.b = b
        self.sayable = sayable
        self.acceptA = acceptA
        self.acceptB = acceptB
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        a = try c.decode(String.self, forKey: .a)
        b = try c.decode(String.self, forKey: .b)
        sayable = try c.decodeIfPresent(Bool.self, forKey: .sayable) ?? true
        acceptA = try c.decodeIfPresent([String].self, forKey: .acceptA) ?? []
        acceptB = try c.decodeIfPresent([String].self, forKey: .acceptB) ?? []
    }

    public func word(_ first: Bool) -> String { first ? a : b }
    public func accepted(_ first: Bool) -> [String] { [word(first)] + (first ? acceptA : acceptB) }
}

/// A sound contrast and its pairs (`Content/pronunciation/minimal-pairs.json`).
public struct MinimalPairSet: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    /// The two sounds, e.g. "/ɪ/ – /iː/".
    public var sounds: String
    /// One short tip for a Spanish speaker.
    public var tip: String
    public var pairs: [MinimalPair]

    public init(id: String, title: String, sounds: String, tip: String, pairs: [MinimalPair]) {
        self.id = id
        self.title = title
        self.sounds = sounds
        self.tip = tip
        self.pairs = pairs
    }
}

/// A paragraph to read aloud (`read-aloud.json`).
public struct ReadAloudPassage: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var cefr: String
    public var title: String
    public var text: String

    public init(id: String, cefr: String, title: String, text: String) {
        self.id = id
        self.cefr = cefr
        self.title = title
        self.text = text
    }
}

/// A word whose stressed syllable moves meaning or is often misplaced (`stress.json`).
public struct StressWord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { word + "." + String(stress) }
    public var word: String
    public var syllables: [String]
    /// 0-based index of the stressed syllable.
    public var stress: Int
    /// A short sentence with the word, so TTS says the right one (PREsent vs preSENT).
    public var carrier: String
    /// One line on why, or "".
    public var note: String

    public init(word: String, syllables: [String], stress: Int, carrier: String, note: String) {
        self.word = word
        self.syllables = syllables
        self.stress = stress
        self.carrier = carrier
        self.note = note
    }
}

/// A line whose tune matters (`intonation.json`).
public struct IntonationLine: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var text: String
    /// How the end should go: rise (yes/no question, checking) or fall (statement, wh-question).
    public var tune: PitchTracker.Ending
    public var note: String

    public init(id: String, text: String, tune: PitchTracker.Ending, note: String) {
        self.id = id
        self.text = text
        self.tune = tune
        self.note = note
    }
}

/// Everything under `Content/pronunciation/`.
public struct PronunciationContent: Sendable, Equatable {
    public var pairSets: [MinimalPairSet]
    public var passages: [ReadAloudPassage]
    public var stress: [StressWord]
    public var intonation: [IntonationLine]

    public init(pairSets: [MinimalPairSet] = [], passages: [ReadAloudPassage] = [], stress: [StressWord] = [],
                intonation: [IntonationLine] = []) {
        self.pairSets = pairSets
        self.passages = passages
        self.stress = stress
        self.intonation = intonation
    }

    /// `root` is the bundled `Content` folder.
    public static func load(from root: URL) throws -> PronunciationContent {
        let dir = root.appendingPathComponent("pronunciation")
        let d = JSONDecoder()
        func read<T: Decodable>(_ name: String, _: T.Type) throws -> T {
            do { return try d.decode(T.self, from: Data(contentsOf: dir.appendingPathComponent(name))) } catch {
                throw ContentError.decode(file: "pronunciation/\(name)", underlying: String(describing: error))
            }
        }
        return try PronunciationContent(pairSets: read("minimal-pairs.json", [MinimalPairSet].self),
                                        passages: read("read-aloud.json", [ReadAloudPassage].self),
                                        stress: read("stress.json", [StressWord].self),
                                        intonation: read("intonation.json", [IntonationLine].self))
    }

    /// Problems a content author should fix (empty when clean).
    public func problems() -> [String] {
        var out: [String] = []
        for set in pairSets {
            var seen = Set<String>()
            for p in set.pairs {
                let a = WordAlignment.normalize(p.a), b = WordAlignment.normalize(p.b)
                if a == b { out.append("\(set.id): \(p.a)/\(p.b) is the same word") }
                if !seen.insert("\(a)|\(b)").inserted { out.append("\(set.id): \(p.a)/\(p.b) twice") }
                if p.acceptA.map(WordAlignment.normalize).contains(b) || p.acceptB.map(WordAlignment.normalize).contains(a) {
                    out.append("\(set.id): \(p.a)/\(p.b) accepts its own pair")
                }
            }
        }
        for w in stress {
            if !w.syllables.indices.contains(w.stress) { out.append("stress \(w.word): index out of range") }
            if w.syllables.joined().lowercased() != w.word.lowercased() { out.append("stress \(w.word): syllables don't spell it") }
            if !WordAlignment.tokens(w.carrier).map(WordAlignment.normalize).contains(WordAlignment.normalize(w.word)) {
                out.append("stress \(w.word): carrier lacks the word")
            }
        }
        for p in passages where !(40...140).contains(WordAlignment.tokens(p.text).count) {
            out.append("passage \(p.id): \(WordAlignment.tokens(p.text).count) words")
        }
        return out
    }
}
