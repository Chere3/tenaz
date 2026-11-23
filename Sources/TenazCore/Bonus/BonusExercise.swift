import Foundation

/// A short exercise from the content bank dropped between vocabulary cards (Review sessions and
/// overlay batches). Not an FSRS card: nothing is scheduled, it is only logged as an exposure.
public enum BonusKind: String, Codable, Sendable, CaseIterable {
    /// A `grammarMC` item: pick the word that fills the gap.
    case grammar
    /// A `buildSentence` item: put the chunks in order.
    case order
    /// One of the learner's own mistakes (`error_ledger`): pick the right version.
    case fix
    /// A `listenResponse` item: hear one line (cached neural audio only), pick the best reply.
    case listen
}

public struct BonusExercise: Equatable, Sendable, Identifiable {
    /// The item id, or `ledger:<id>` for a mistake.
    public var id: String
    public var kind: BonusKind
    /// grammar: the sentence with `____`; order: the line it answers; fix: the instruction;
    /// listen: the spoken line (shown only after answering).
    public var text: String
    /// fix: the rule in a few words; listen: the voice.
    public var detail: String?
    public var options: [String]
    public var correctOption: Int?
    /// order: the chunks in display (shuffled) order.
    public var chunks: [String]
    /// order: every accepted full sentence, first = the model answer.
    public var answers: [String]
    public var explanation: String?
    /// The bank item it came from (nil for a mistake), for the exposure log.
    public var item: ExamItem?

    public init(id: String, kind: BonusKind, text: String, detail: String? = nil, options: [String] = [], correctOption: Int? = nil,
                chunks: [String] = [], answers: [String] = [], explanation: String? = nil, item: ExamItem? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.detail = detail
        self.options = options
        self.correctOption = correctOption
        self.chunks = chunks
        self.answers = answers
        self.explanation = explanation
        self.item = item
    }

    public var isChoice: Bool { kind != .order }

    /// The right answer in words (the option, or the model sentence).
    public var answerText: String {
        if let i = correctOption, options.indices.contains(i) { return options[i] }
        return answers.first ?? ""
    }

    public func isCorrect(choice: Int) -> Bool { correctOption == choice }

    /// Chunks in the order the learner tapped them, compared like the exam's `buildSentence` scoring.
    public func isCorrect(order: [String]) -> Bool {
        let attempt = ObjectiveScorer.normalize(order.joined(separator: " "))
        return answers.contains { ObjectiveScorer.normalize($0) == attempt }
    }

    /// The `exposure` row for showing it (surface `review`, group kept so exams hide its siblings).
    public func exposure(at date: Date) -> ExposureRecord {
        if let item { return ExposureRecord(item: item, surface: .review, at: date) }
        return ExposureRecord(itemId: id, surface: .review, at: date)
    }
}

/// How the learner answered a bonus exercise.
public struct BonusResult: Equatable, Sendable {
    public var correct: Bool
    public var chosen: Int?
    public var built: [String]

    public init(correct: Bool, chosen: Int? = nil, built: [String] = []) {
        self.correct = correct
        self.chosen = chosen
        self.built = built
    }
}
