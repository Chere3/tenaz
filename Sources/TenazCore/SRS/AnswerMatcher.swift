import Foundation

/// Compares typed answers with the target (PLAN F3): normalization, accepted variants, a one-letter
/// slip on a long word, and (recall phrases only) contractions and one missing small word.
public enum AnswerMatcher {
    /// Shortest word where a one-letter slip still counts (as Hard).
    public static let nearMissMinLetters = 6

    /// Small words whose absence leaves a recall phrase understandable. Prepositions, particles,
    /// auxiliaries and "not" are left out on purpose: they are usually the point of the phrase.
    static let droppableWords: Set<String> = [
        "a", "an", "the", "it", "this", "that", "these", "those", "i", "you", "we", "they",
        "my", "your", "our", "their", "his", "her", "here", "there", "just", "now",
    ]
    /// Shortest phrase (in words) where one missing small word still counts (as Hard).
    public static let missingWordMinWords = 4

    /// Grades a typed answer to `prompt`. Only recall cards (Spanish cue, whole phrase) get the lenient
    /// phrase rules: a gap card's blank is the grammar point, so "started" for "have started" is wrong.
    public static func match(_ typed: String, prompt: CardPrompt) -> MatchResult {
        let result = match(typed, expected: prompt.expected ?? "", accepted: prompt.accepted, phrase: prompt.type == .recall)
        guard result == .wrong else { return result }
        let t = expandContractions(normalize(typed))
        return prompt.almost.contains { expandContractions(normalize($0)) == t } ? .otherWords : .wrong
    }

    public static func match(_ typed: String, expected: String, accepted: [String] = [], phrase: Bool = false) -> MatchResult {
        let t = normalize(typed)
        guard !t.isEmpty else { return .wrong }
        if t == normalize(expected) { return .exact }
        let targets = ([expected] + accepted).map(normalize)
        if targets.contains(t) { return .accepted }
        if phrase, targets.contains(where: { expandContractions($0) == expandContractions(t) }) { return .accepted }
        if targets.contains(where: { isNearMiss(t, $0) }) { return .nearMiss }
        guard phrase else { return .wrong }
        func bare(_ s: String) -> String { s.replacingOccurrences(of: "'", with: "") }
        if targets.contains(where: { bare($0) == bare(t) }) { return .nearMiss }
        for target in targets { if let word = missingWord(t, target) { return .missingWord(word) } }
        return .wrong
    }

    /// Lowercase, straight apostrophes, no punctuation, single spaces (shared with exam scoring). The
    /// accents a Spanish keyboard types for an apostrophe count as one.
    public static func normalize(_ s: String) -> String {
        var s = s
        for mark in ["\u{B4}", "`", "\u{2018}"] { s = s.replacingOccurrences(of: mark, with: "'") }
        return ObjectiveScorer.normalize(s)
    }

    /// The one small word `typed` lacks to be `target`, or nil.
    static func missingWord(_ typed: String, _ target: String) -> String? {
        let a = typed.split(separator: " "), b = target.split(separator: " ")
        guard b.count >= missingWordMinWords, a.count == b.count - 1 else { return nil }
        for i in b.indices where droppableWords.contains(String(b[i])) {
            var rest = b
            rest.remove(at: i)
            if rest == a { return String(b[i]) }
        }
        return nil
    }

    /// "you're" → "you are". `'s` only after words where it can't be a possessive; `'d` is ambiguous
    /// (had / would), so it stays.
    static func expandContractions(_ s: String) -> String {
        let isWords: Set<String> = ["it", "that", "what", "who", "where", "how", "here", "there", "he", "she"]
        return s.split(separator: " ").map { word -> String in
            let w = String(word)
            if w == "can't" { return "can not" }
            if w == "cannot" { return "can not" }
            if w == "won't" { return "will not" }
            if w == "let's" { return "let us" }
            for (ending, full) in [("n't", " not"), ("'re", " are"), ("'ll", " will"), ("'ve", " have"), ("'m", " am")] where w.hasSuffix(ending) {
                return w.dropLast(ending.count) + full
            }
            if w.hasSuffix("'s"), isWords.contains(String(w.dropLast(2))) { return w.dropLast(2) + " is" }
            return w
        }.joined(separator: " ")
    }

    /// Same words except exactly one, which is one edit away from a target word of 6+ letters.
    static func isNearMiss(_ typed: String, _ target: String) -> Bool {
        let a = typed.split(separator: " ").map(String.init)
        let b = target.split(separator: " ").map(String.init)
        guard a.count == b.count else { return false }
        let diffs = zip(a, b).filter { $0 != $1 }
        guard diffs.count == 1, let (x, y) = diffs.first else { return false }
        return y.count >= nearMissMinLetters && levenshtein(x, y) == 1
    }

    public static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }
}
