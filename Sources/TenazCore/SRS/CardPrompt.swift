import Foundation

/// What one card shows and what counts as right, built from the bundled `VocabEntry`.
public struct CardPrompt: Equatable, Sendable {
    public var type: CardType
    /// Main line (English chunk, cloze sentence, Spanish cue, ...).
    public var text: String
    /// Secondary line, or nil.
    public var hint: String?
    /// Recognition only: four options and the right one.
    public var options: [String]
    public var correctOption: Int?
    /// Typed cards: the target answer and other answers graded as fully right.
    public var expected: String?
    public var accepted: [String]
    /// Good English that is not the target, graded Hard (`VocabEntry.almost`).
    public var almost: [String] = []

    /// Answered by picking an option.
    public var isChoice: Bool { !options.isEmpty }
    /// A typed card shown as a choice (see `eased`).
    public var isEased: Bool { isChoice && type != .recognition }
    /// The right answer as text.
    public var answerText: String {
        expected ?? correctOption.flatMap { options.indices.contains($0) ? options[$0] : nil } ?? ""
    }

    /// The card types a note gets at import: R/C/L (error patterns: C only), K when a collocation has a
    /// slot, and P (locked by `CardUnlock` until C or L is stable). S waits for speech (M12).
    public static func importTypes(for entry: VocabEntry, kind: NoteKind) -> [CardType] {
        var types: [CardType] = kind == .pattern ? [.cloze] : [.recognition, .cloze, .recall]
        if collocationSlot(entry) != nil { types.append(.collocation) }
        types.append(.production)
        return types
    }

    /// `glossPool` supplies the wrong Spanish options for recognition cards. `contextSeed` picks the
    /// cloze sentence among `cloze` and the entry's `examples` (same answer whichever is shown).
    public static func make(entry: VocabEntry, type: CardType, glossPool: [String], contextSeed: UInt64 = 0) -> CardPrompt {
        var prompt = base(entry: entry, type: type, glossPool: glossPool, contextSeed: contextSeed)
        prompt.almost = entry.almost ?? []
        return prompt
    }

    private static func base(entry: VocabEntry, type: CardType, glossPool: [String], contextSeed: UInt64) -> CardPrompt {
        let seed = stableHash(entry.id)
        switch type {
        case .recognition:
            var wrong: [String] = []
            let pool = glossPool.filter { $0.lowercased() != entry.es.lowercased() }
            let start = Int(seed % UInt64(max(pool.count, 1)))
            for j in 0..<pool.count where wrong.count < 3 {
                let g = pool[(start + j) % pool.count]
                if !wrong.contains(g) { wrong.append(g) }
            }
            let at = Int(seed % UInt64(wrong.count + 1))
            var options = wrong
            options.insert(entry.es, at: at)
            return CardPrompt(type: type, text: entry.headword, hint: entry.example, options: options, correctOption: at, expected: nil, accepted: [])
        case .cloze:
            let contexts = clozeContexts(entry)
            return typed(type, contexts[Int(contextSeed % UInt64(contexts.count))], hint: entry.es, expected: entry.answer, also: [])
        case .recall:
            // `answer` may be an inflected form of the headword, but one word of a phrase is not the phrase.
            let words = { (s: String) in s.split(separator: " ").count }
            let answer = words(entry.answer) >= words(entry.headword) ? [entry.answer] : []
            return typed(type, entry.es, hint: entry.definition, expected: entry.headword, also: answer + (entry.accepted ?? []))
        case .collocation:
            let slot = collocationSlot(entry) ?? (entry.cloze, entry.answer)
            return typed(type, slot.prompt, hint: entry.es, expected: slot.answer, also: [])
        case .production:
            return CardPrompt(type: type, text: "Write a sentence using \"\(entry.headword)\".", hint: entry.definition, options: [], correctOption: nil, expected: nil, accepted: [])
        case .spelling:
            return typed(type, entry.headword, hint: entry.es, expected: entry.headword, also: [])
        }
    }

    /// The same card as a contrast exercise: pick the answer among look-alikes. Used after a card was
    /// stopped or became a leech, before typing it again. On gap cards the learner's own repeated
    /// `mistakes` come first when they contrast in form ("started" / "have started", "on" / "of"); a
    /// different word ("big" for "large") could fit the gap too, so it is never offered as wrong.
    /// nil when there are not two wrong options to offer.
    public static func eased(_ full: CardPrompt, entry: VocabEntry, mistakes: [String], seed: UInt64) -> CardPrompt? {
        guard [.cloze, .recall, .collocation].contains(full.type), let expected = full.expected else { return nil }
        var wrong: [String] = []
        var seen: Set<String> = [AnswerMatcher.normalize(expected)]
        func offer(_ option: String) {
            guard wrong.count < 3, AnswerMatcher.match(option, prompt: full) == .wrong,
                  seen.insert(AnswerMatcher.normalize(option)).inserted else { return }
            wrong.append(option)
        }
        if full.type != .recall {
            for m in mistakes.filter({ contrasts($0, with: expected) }).prefix(2) { offer(m) }
        }
        if AnswerMatcher.normalize(expected) == AnswerMatcher.normalize(entry.answer) {
            entry.distractors.forEach(offer)
        } else if let r = wholeWordRange(of: entry.answer, in: expected) {
            let lower = expected[r].first?.isLowercase == true
            for d in entry.distractors { offer(expected.replacingCharacters(in: r, with: lower ? d.lowercased() : d)) }
        }
        guard wrong.count >= 2 else { return nil }
        var prompt = full
        let at = Int(seed % UInt64(wrong.count + 1))
        prompt.options = wrong
        prompt.options.insert(expected, at: at)
        prompt.correctOption = at
        return prompt
    }

    private static let prepositions: Set<String> = [
        "about", "at", "by", "for", "from", "in", "into", "of", "off", "on", "onto", "out", "over", "to", "up", "with",
    ]

    /// The two differ in form or preposition, not in word choice.
    private static func contrasts(_ mistake: String, with expected: String) -> Bool {
        let a = Set(AnswerMatcher.normalize(mistake).split(separator: " ").map(String.init))
        let b = Set(AnswerMatcher.normalize(expected).split(separator: " ").map(String.init))
        guard !a.isEmpty, !b.isEmpty else { return false }
        return !a.isDisjoint(with: b) || (a.isSubset(of: prepositions) && b.isSubset(of: prepositions))
    }

    /// The first collocation that contains the answer (or headword) plus other words, with that part blanked.
    public static func collocationSlot(_ entry: VocabEntry) -> (prompt: String, answer: String)? {
        for phrase in entry.collocations {
            for target in [entry.answer, entry.headword] where !target.isEmpty {
                guard phrase.lowercased() != target.lowercased(), let r = wholeWordRange(of: target, in: phrase) else { continue }
                return (phrase.replacingCharacters(in: r, with: "____"), String(phrase[r]))
            }
        }
        return nil
    }

    /// `cloze` first, then each distinct example blanked at its first whole-word `answer`.
    public static func clozeContexts(_ entry: VocabEntry) -> [String] {
        var out = [entry.cloze]
        for e in entry.examples ?? [] {
            if let c = clozeBlank(e, answer: entry.answer), !out.contains(c) { out.append(c) }
        }
        return out
    }

    /// The sentence with its first whole-word `answer` replaced by `____`, or nil.
    public static func clozeBlank(_ sentence: String, answer: String) -> String? {
        guard !answer.isEmpty, let r = wholeWordRange(of: answer, in: sentence) else { return nil }
        return sentence.replacingCharacters(in: r, with: "____")
    }

    /// Seed for the cloze context: a new sentence per review, the same on every launch.
    public static func contextSeed(for card: CardRecord) -> UInt64 { stableHash("\(card.id)#\(card.reps)") }

    private static func typed(_ type: CardType, _ text: String, hint: String?, expected: String, also: [String]) -> CardPrompt {
        let accepted = also.filter { $0.lowercased() != expected.lowercased() }
        return CardPrompt(type: type, text: text, hint: hint, options: [], correctOption: nil, expected: expected, accepted: accepted)
    }

    private static func wholeWordRange(of target: String, in phrase: String) -> Range<String.Index>? {
        var search = phrase.startIndex..<phrase.endIndex
        while let r = phrase.range(of: target, options: .caseInsensitive, range: search) {
            let beforeOK = r.lowerBound == phrase.startIndex || !phrase[phrase.index(before: r.lowerBound)].isLetter
            let afterOK = r.upperBound == phrase.endIndex || !phrase[r.upperBound].isLetter
            if beforeOK, afterOK { return r }
            search = r.upperBound..<phrase.endIndex
        }
        return nil
    }

    /// FNV-1a, so option order is the same on every launch (`hashValue` is seeded per process).
    static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01B3 }
        return h
    }
}
