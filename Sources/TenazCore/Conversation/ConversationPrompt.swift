import Foundation

/// One recast of the learner's words: the minimal wrong span, the fix, a short why.
public struct ConversationCorrection: Codable, Equatable, Hashable, Sendable {
    public var said: String
    public var better: String
    public var why: String
    public var category: String

    public init(said: String, better: String, why: String, category: String) {
        self.said = said
        self.better = better
        self.why = why
        self.category = category
    }
}

/// Claude's answer to one learner turn: Tena's spoken line plus hidden corrections (never spoken).
public struct ConversationReply: Codable, Equatable, Sendable {
    public var reply: String
    public var corrections: [ConversationCorrection]

    public init(reply: String, corrections: [ConversationCorrection] = []) {
        self.reply = reply
        self.corrections = corrections
    }
}

/// The end-of-session rubric (0-5 each), phrases to keep and the fixes worth reviewing.
public struct ConversationSummary: Codable, Equatable, Sendable {
    public var fluency: Int
    public var grammar: Int
    public var vocabulary: Int
    public var task: Int
    public var phrases: [String]
    public var fixes: [ConversationCorrection]
    public var note: String

    public init(fluency: Int, grammar: Int, vocabulary: Int, task: Int, phrases: [String], fixes: [ConversationCorrection], note: String) {
        self.fluency = fluency
        self.grammar = grammar
        self.vocabulary = vocabulary
        self.task = task
        self.phrases = phrases
        self.fixes = fixes
        self.note = note
    }

    /// Mean of the four criteria on 0...1.
    public var score: Double {
        let parts = [fluency, grammar, vocabulary, task].map { Double(min(max($0, 0), 5)) }
        return parts.reduce(0, +) / (5 * Double(parts.count))
    }
}

/// Builds the slim `claude -p` calls (system, prompt, schema) and cleans what comes back.
public enum ConversationPrompt {
    public static let maxCorrections = 2
    public static let maxSummaryFixes = 3
    public static let maxPhrases = 4
    /// Turns of history sent with each call (every call is stateless).
    public static let historyTurns = 8
    public static let level = "B2, aiming for C1"

    /// Categories a spoken turn can never have: the recogniser, not the learner, chose them.
    static let writtenOnly: Set<String> = ["spelling", "punctuation"]

    public static func replySystem(_ s: ConversationSituation) -> String {
        let role = s.isTOEFL
            ? "You are Tena, a TOEFL speaking coach. After each timed answer, give one or two warm spoken sentences on its content and organisation (no score, no question)."
            : "You are Tena in a spoken English role-play. \(s.brief) Stay in role. Reply naturally in 1-3 short spoken sentences and usually end with a question that keeps the talk going."
        return """
        \(role) The learner is an adult Spanish speaker, level \(level), who works in English meetings. Goal: \(s.goal)
        Never explain grammar in the reply. Separately list at most \(maxCorrections) corrections of the learner's LAST turn: \
        only real errors or clearly unnatural phrasing a C1 speaker would avoid. Give the minimal wrong span as said (a few words), \
        the fixed span as better, why in under 12 words, and a category. Spoken turns come from speech recognition: ignore \
        spelling, punctuation, capitalisation and words that look misheard. An empty list is fine.
        """
    }

    public static func replyPrompt(_ s: ConversationSituation, turns: [ConversationTurn], closing: Bool) -> String {
        var text = "Dialogue so far:\n" + dialogue(turns)
        if closing, !s.isTOEFL { text += "\n\nThis is the last exchange: close the conversation naturally in role, without a new question." }
        return text
    }

    public static func summarySystem(_ s: ConversationSituation) -> String {
        """
        You rate a spoken English practice session for an adult Spanish speaker, level \(level). Task: \(s.goal)
        Score 0-5 each: fluency (flow, pauses, rate), grammar, vocabulary (range, precision, natural collocations), task \
        (did they achieve the goal). 3 = B1, 4 = B2, 5 = C1. Give up to \(maxPhrases) short useful phrases for this situation \
        the learner could use next time, up to \(maxSummaryFixes) of the most important fixes (minimal span said, better, why \
        under 12 words, category), and one encouraging sentence as note. Spoken turns come from speech recognition: ignore \
        spelling, punctuation and likely mishearings.
        """
    }

    public static func summaryPrompt(_ s: ConversationSituation, turns: [ConversationTurn]) -> String {
        var text = "Session (\(s.title)):\n" + dialogue(turns, limit: 40)
        let spoken = turns.filter { $0.speaker == .learner && !$0.typed }
        let rates = spoken.compactMap(\.speakingRate)
        let pauses = spoken.compactMap(\.averagePause)
        if !rates.isEmpty {
            text += String(format: "\n\nMeasured on spoken turns: %.0f words per minute", rates.reduce(0, +) / Double(rates.count))
            if !pauses.isEmpty { text += String(format: ", average pause %.2f s", pauses.reduce(0, +) / Double(pauses.count)) }
            text += "."
        }
        if spoken.isEmpty { text += "\n\nAll learner turns were typed: rate fluency from the text alone." }
        return text
    }

    static func dialogue(_ turns: [ConversationTurn], limit: Int = historyTurns) -> String {
        turns.suffix(limit).map { t in
            t.speaker == .tena ? "Tena: \(t.text)" : "Learner (\(t.typed ? "typed" : "spoken")): \(t.text)"
        }.joined(separator: "\n")
    }

    static var correction: [String: Any] {
        [
            "type": "object",
            "properties": [
                "said": ["type": "string"], "better": ["type": "string"], "why": ["type": "string"],
                "category": ["type": "string", "enum": GradingRubric.errorCategories],
            ],
            "required": ["said", "better", "why", "category"],
            "additionalProperties": false,
        ]
    }

    public static var replySchema: String {
        json([
            "type": "object",
            "properties": [
                "reply": ["type": "string"],
                "corrections": ["type": "array", "items": correction, "maxItems": maxCorrections],
            ],
            "required": ["reply", "corrections"],
            "additionalProperties": false,
        ])
    }

    public static var summarySchema: String {
        let score: [String: Any] = ["type": "integer", "minimum": 0, "maximum": 5]
        return json([
            "type": "object",
            "properties": [
                "fluency": score, "grammar": score, "vocabulary": score, "task": score,
                "phrases": ["type": "array", "items": ["type": "string"], "maxItems": maxPhrases],
                "fixes": ["type": "array", "items": correction, "maxItems": maxSummaryFixes],
                "note": ["type": "string"],
            ],
            "required": ["fluency", "grammar", "vocabulary", "task", "phrases", "fixes", "note"],
            "additionalProperties": false,
        ])
    }

    private static func json(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Cleaning

    /// Trims, drops empty or no-op pairs, unknown categories, written-only categories on spoken
    /// turns, and duplicates; caps the count.
    public static func clean(_ list: [ConversationCorrection], spoken: Bool, limit: Int = maxCorrections) -> [ConversationCorrection] {
        var seen = Set<String>()
        var out: [ConversationCorrection] = []
        for var c in list {
            c.said = c.said.trimmingCharacters(in: .whitespacesAndNewlines)
            c.better = c.better.trimmingCharacters(in: .whitespacesAndNewlines)
            c.why = c.why.trimmingCharacters(in: .whitespacesAndNewlines)
            c.category = c.category.lowercased()
            guard !c.said.isEmpty, !c.better.isEmpty, c.said.caseInsensitiveCompare(c.better) != .orderedSame else { continue }
            if !GradingRubric.errorCategories.contains(c.category) { c.category = "other" }
            if spoken, writtenOnly.contains(c.category) { continue }
            // Punctuation or case alone is not a spoken error either.
            if spoken, letters(c.said) == letters(c.better) { continue }
            guard seen.insert(c.said.lowercased()).inserted else { continue }
            out.append(c)
            if out.count == limit { break }
        }
        return out
    }

    public static func clean(_ reply: ConversationReply, spoken: Bool) -> ConversationReply {
        let text = reply.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConversationReply(reply: text, corrections: clean(reply.corrections, spoken: spoken))
    }

    public static func clean(_ summary: ConversationSummary, anySpoken: Bool) -> ConversationSummary {
        var s = summary
        s.phrases = Array(s.phrases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(maxPhrases))
        s.fixes = clean(s.fixes, spoken: anySpoken, limit: maxSummaryFixes)
        s.note = s.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return s
    }

    private static func letters(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) || $0 == " " }.map(Character.init))
            .split(separator: " ").joined(separator: " ")
    }
}
