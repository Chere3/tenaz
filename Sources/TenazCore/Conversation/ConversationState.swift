import Foundation

public struct ConversationTurn: Codable, Equatable, Sendable {
    public enum Speaker: String, Codable, Sendable { case tena, learner }
    public var speaker: Speaker
    public var text: String
    public var typed: Bool
    /// Recasts for a learner turn, shown after Tena answers.
    public var corrections: [ConversationCorrection]
    public var speakingRate: Double?
    public var averagePause: Double?

    public init(speaker: Speaker, text: String, typed: Bool = false, corrections: [ConversationCorrection] = [],
                speakingRate: Double? = nil, averagePause: Double? = nil) {
        self.speaker = speaker
        self.text = text
        self.typed = typed
        self.corrections = corrections
        self.speakingRate = speakingRate
        self.averagePause = averagePause
    }

    public var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// Where a session is. Half duplex: the learner can only speak in `.listening`.
public enum ConversationPhase: Equatable, Sendable {
    /// Tena is talking (TTS). Barge-in moves straight to `.listening`.
    case tenaSpeaking
    /// TOEFL: the silent preparation clock; the mic stays closed.
    case preparing
    /// The learner's turn: mic or typing.
    case listening
    /// Waiting for Claude; `attempt` starts at 1.
    case thinking(attempt: Int)
    /// Claude failed twice; the learner's turn is kept for a manual retry.
    case failed(String)
    /// Waiting for the end-of-session rubric.
    case summarizing
    case done
}

/// The turn state machine (pure; the app drives the voice, mic and Claude around it). Every
/// transition checks the phase, so a late result from a cancelled step changes nothing.
public struct ConversationState: Equatable, Sendable {
    public static let automaticAttempts = 2

    public let situation: ConversationSituation
    public private(set) var turns: [ConversationTurn] = []
    public private(set) var phase: ConversationPhase = .tenaSpeaking
    /// TOEFL: the task being answered.
    public private(set) var taskIndex = 0
    public private(set) var summary: ConversationSummary?
    /// True once Tena's closing line is out: after she finishes speaking, the session summarises.
    public private(set) var closing = false

    public init(situation: ConversationSituation) {
        self.situation = situation
        turns = [ConversationTurn(speaker: .tena, text: situation.opener)]
    }

    public var learnerTurns: Int { turns.filter { $0.speaker == .learner }.count }
    public var typedTurns: Int { turns.filter { $0.speaker == .learner && $0.typed }.count }
    public var learnerWords: Int { turns.filter { $0.speaker == .learner }.map(\.wordCount).reduce(0, +) }
    public var lastTena: String? { turns.last { $0.speaker == .tena }?.text }
    public var currentTask: ToeflTask? { situation.tasks.indices.contains(taskIndex) ? situation.tasks[taskIndex] : nil }
    /// The next reply should wrap up (role-play's last turn).
    public var isLastExchange: Bool { learnerTurns >= situation.maxTurns }
    public var isFinished: Bool { phase == .summarizing || phase == .done }

    /// Tena finished speaking (or was cut off by barge-in).
    public mutating func tenaDone() {
        guard phase == .tenaSpeaking else { return }
        if closing { phase = .summarizing } else if situation.isTOEFL { phase = .preparing } else { phase = .listening }
    }

    /// TOEFL: barge-in or the prep clock ran out.
    public mutating func prepDone() {
        if phase == .preparing { phase = .listening }
    }

    /// Barge-in: the learner wants to talk now (skips TOEFL prep too).
    public mutating func bargeIn() {
        if phase == .tenaSpeaking || phase == .preparing { phase = closing ? .summarizing : .listening }
    }

    /// The learner's turn. False (nothing changes) when it is not their turn or the text is empty.
    @discardableResult
    public mutating func learner(_ text: String, typed: Bool, speakingRate: Double? = nil, averagePause: Double? = nil) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .listening, !clean.isEmpty else { return false }
        turns.append(ConversationTurn(speaker: .learner, text: clean, typed: typed, speakingRate: speakingRate, averagePause: averagePause))
        phase = .thinking(attempt: 1)
        return true
    }

    /// Claude answered: corrections go on the learner's last turn, Tena's line (plus the next TOEFL
    /// task) is appended, and she speaks. Returns what she should say, or nil if this was stale.
    @discardableResult
    public mutating func replyArrived(_ reply: ConversationReply) -> String? {
        guard case .thinking = phase, let last = turns.indices.last, turns[last].speaker == .learner else { return nil }
        let cleaned = ConversationPrompt.clean(reply, spoken: !turns[last].typed)
        turns[last].corrections = cleaned.corrections
        var line = cleaned.reply
        if situation.isTOEFL {
            taskIndex += 1
            if let next = currentTask {
                line = [line, "Next question. \(next.spoken)"].filter { !$0.isEmpty }.joined(separator: " ")
            } else {
                line = [line, "That's the whole set. Well done."].filter { !$0.isEmpty }.joined(separator: " ")
                closing = true
            }
        } else if isLastExchange {
            closing = true
        }
        if line.isEmpty { line = "Mm-hm. Go on." }
        turns.append(ConversationTurn(speaker: .tena, text: line))
        phase = .tenaSpeaking
        return line
    }

    /// Claude failed: true = try again now (automatic), false = wait for `retry()`.
    @discardableResult
    public mutating func replyFailed(_ message: String) -> Bool {
        guard case let .thinking(attempt) = phase else { return false }
        if attempt < Self.automaticAttempts {
            phase = .thinking(attempt: attempt + 1)
            return true
        }
        phase = .failed(message)
        return false
    }

    public mutating func retry() {
        if case .failed = phase { phase = .thinking(attempt: 1) }
    }

    /// The learner (or Tena's closing line) ends the session. True only the first time.
    @discardableResult
    public mutating func requestEnd() -> Bool {
        guard !isFinished else { return false }
        phase = .summarizing
        return true
    }

    /// The rubric arrived, or nil when Claude could not score (the session still counts, unscored).
    public mutating func summaryArrived(_ s: ConversationSummary?) {
        guard phase == .summarizing else { return }
        let anySpoken = turns.contains { $0.speaker == .learner && !$0.typed }
        summary = s.map { ConversationPrompt.clean($0, anySpoken: anySpoken) }
        phase = .done
    }

    /// Every correction of the session (per turn, then the summary's), deduplicated.
    public var allCorrections: [ConversationCorrection] {
        var seen = Set<String>()
        return (turns.flatMap(\.corrections) + (summary?.fixes ?? [])).filter {
            seen.insert("\($0.category)|\($0.said.lowercased())").inserted
        }
    }
}
