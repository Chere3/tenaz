import Foundation
import Observation
import TenazCore

/// One batch of up to 3 words on the overlay (F1): grade each answer, save it, award XP, show the
/// reward or the penalty, and end with an outcome. No UI and no window code here. One slot may be a
/// bonus exercise from the bank instead of a card (never slot 0): graded locally, no FSRS, no XP.
@Observable
final class OverlayModel {
    let mode: OverlayMode
    private(set) var items: [SessionItem]
    private(set) var index = 0
    private(set) var phase = OverlayPhase.asking
    var text = ""
    var showHint = false
    private(set) var correctCount = 0
    private(set) var xpTotal = 0
    private(set) var earlyInputSeen = false
    let skipCost: Int
    let snoozesLeft: Int
    let shownAt: Date
    /// Ends the surface with an outcome (the coordinator logs and closes).
    var onFinish: (IntrusionOutcome) -> Void = { _ in }
    /// Penalties charged by this surface, refunded if a meeting closes it.
    private(set) var appliedPenaltyIds: [Int64] = []
    /// Vitality the last skip actually cost (0 when waived or Response cost is off), for `hatch_event`.
    private(set) var skipCharged = 0
    /// Any answer given in this batch: a watchdog close then is not an ignored overlay.
    private(set) var answeredAny = false
    let bonus: BonusExercise?
    /// The slot (0-based, among `total`) the bonus takes.
    let bonusSlot: Int?
    /// Order bonus: chunk indices tapped so far.
    private(set) var placed: [Int] = []
    /// The bonus slot reached the screen (the coordinator logs the exposure).
    var onBonusShown: (BonusExercise) -> Void = { _ in }
    /// The bonus was answered (the coordinator saves the result).
    var onBonusAnswered: (BonusResultRecord) -> Void = { _ in }
    private let speaker: ExamSpeaking?

    private var session: ReviewSession
    private let reviewStore: ReviewStore?
    private let gamification: GamificationEngine?
    private let inputGuard: EarlyInputGuard
    private var questionShownAt: Date
    private var failedCardIds: Set<String> = []
    private var advanceTask: Task<Void, Never>?

    init(items: [SessionItem], mode: OverlayMode, reviewStore: ReviewStore?, gamification: GamificationEngine?,
         skipCost: Int, snoozesLeft: Int, shownAt: Date = Date(), bonus: BonusExercise? = nil, bonusSlot: Int? = nil,
         speaker: ExamSpeaking? = nil) {
        self.items = items
        let slot = bonus == nil || items.isEmpty ? nil : min(max(1, bonusSlot ?? items.count), items.count)
        self.bonus = slot == nil ? nil : bonus
        self.bonusSlot = slot
        self.speaker = speaker
        self.mode = mode
        self.reviewStore = reviewStore
        self.gamification = gamification
        self.skipCost = skipCost
        self.snoozesLeft = snoozesLeft
        self.shownAt = shownAt
        questionShownAt = shownAt
        inputGuard = EarlyInputGuard(shownAt: shownAt)
        session = ReviewSession(items: items, surface: .overlay)
        _ = session.next(now: shownAt)
    }

    var total: Int { items.count + (bonus == nil ? 0 : 1) }
    var isBonusSlot: Bool { bonusSlot == index }
    var currentBonus: BonusExercise? { isBonusSlot ? bonus : nil }

    var current: SessionItem? {
        guard !isBonusSlot else { return nil }
        let card = index - (bonusSlot.map { index > $0 ? 1 : 0 } ?? 0)
        return items.indices.contains(card) ? items[card] : nil
    }

    /// Typing in the first 600 ms is discarded (keys meant for another app).
    func textChanged(_ new: String, now: Date = Date()) {
        guard !inputGuard.acceptsTyping(at: now), !new.isEmpty else { return }
        earlyInputSeen = true
        text = ""
    }

    /// Return: grade the typed answer, or move on from a wrong answer.
    func submit(now: Date = Date()) {
        switch phase {
        case .wrong: advance()
        case .asking:
            if let bonus = currentBonus {
                guard inputGuard.acceptsSubmit(at: now), bonus.kind == .order, placed.count == bonus.chunks.count else { return }
                let built = placed.map { bonus.chunks[$0] }
                return gradeBonus(bonus, correct: bonus.isCorrect(order: built), given: built.joined(separator: " "))
            }
            guard inputGuard.acceptsSubmit(at: now), let item = current, !item.prompt.isChoice else { return }
            let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !typed.isEmpty else { return }
            grade(.typed(typed), given: typed, item: item, mode: .typed, now: now)
        default: break
        }
    }

    /// 1-4 or a click on an option.
    func choose(_ option: Int, now: Date = Date()) {
        if let bonus = currentBonus {
            guard phase == .asking, inputGuard.acceptsSubmit(at: now), bonus.isChoice, bonus.options.indices.contains(option) else { return }
            return gradeBonus(bonus, correct: bonus.isCorrect(choice: option), given: bonus.options[option])
        }
        guard phase == .asking, inputGuard.acceptsSubmit(at: now), let item = current, item.prompt.isChoice,
              item.prompt.options.indices.contains(option) else { return }
        grade(.choice(option), given: item.prompt.options[option], item: item, mode: .choice, now: now)
    }

    func toggleHint() { if phase == .asking { showHint.toggle() } }

    /// Order bonus: add a chunk, or take the last one back.
    func place(_ chunk: Int, now: Date = Date()) {
        guard phase == .asking, inputGuard.acceptsSubmit(at: now), let bonus = currentBonus, bonus.kind == .order,
              bonus.chunks.indices.contains(chunk), !placed.contains(chunk) else { return }
        placed.append(chunk)
    }

    func unplace() {
        guard phase == .asking, currentBonus != nil, !placed.isEmpty else { return }
        placed.removeLast()
    }

    /// Listening bonus: plays only when asked (an overlay never makes sound on its own).
    func play() {
        guard let bonus = currentBonus, bonus.kind == .listen, let speaker else { return }
        let lines = bonus.speech
        Task { @MainActor in _ = await speaker.speak(lines) }
    }

    private func gradeBonus(_ bonus: BonusExercise, correct: Bool, given: String) {
        speaker?.stop()
        answeredAny = true
        let now = Date()
        onBonusAnswered(BonusResultRecord(bonus, correct: correct, answer: given, durationMs: Int(now.timeIntervalSince(questionShownAt) * 1000),
                                          surface: .overlay, at: now))
        if correct {
            correctCount += 1
            phase = .correct(xp: 0)
            scheduleAdvance(after: .milliseconds(850))
        } else {
            phase = .wrong(expected: bonus.answerText, given: given)
            scheduleAdvance(after: .seconds(4))
        }
    }

    func escape(_ action: OverlayEscape) {
        advanceTask?.cancel()
        speaker?.stop()
        switch action {
        case .skip:
            if let fx = try? gamification?.handle(.overlaySkipped), let penalty = fx.penalty {
                if let id = penalty.eventId { appliedPenaltyIds.append(id) }
                skipCharged = -penalty.vitality
            }
            onFinish(.skipped)
        case .snooze: onFinish(.snoozed)
        case .meeting: onFinish(.deferredMeeting)
        }
    }

    /// The 90 s watchdog closed the batch. With no answer given it was ignored: a miss, priced
    /// under Response cost and the daily caps. Returns whether it was ignored.
    func timedOut() -> Bool {
        advanceTask?.cancel()
        speaker?.stop()
        guard !answeredAny else { return false }
        if let fx = try? gamification?.handle(.overlayTimedOut), let id = fx.penalty?.eventId { appliedPenaltyIds.append(id) }
        return true
    }

    /// A meeting started while the overlay was up: give back anything this batch charged.
    func refundPenalties() {
        for id in appliedPenaltyIds { _ = try? gamification?.handle(.penaltyRefunded(eventId: id)) }
        appliedPenaltyIds.removeAll()
    }

    private func grade(_ answer: ReviewAnswer, given: String, item: SessionItem, mode: InputMode, now: Date) {
        let ms = Int(now.timeIntervalSince(questionShownAt) * 1000)
        guard let outcome = try? session.submit(answer, durationMs: ms, inputMode: mode, at: now) else { return }
        answeredAny = true
        try? reviewStore?.record(outcome)
        let correct = outcome.rating != .again
        let fx = try? gamification?.handle(.reviewAnswered(AnsweredReview(
            cardId: item.card.id, correct: correct, difficulty: item.card.difficulty ?? 5,
            correctedAfterFail: correct && failedCardIds.contains(item.card.id), usedHint: showHint)))
        if correct {
            correctCount += 1
            let xp = fx?.xp ?? 0
            xpTotal += xp
            let fix = fix(outcome.match, expected: item.prompt.answerText)
            phase = .correct(xp: xp, fix: fix)
            scheduleAdvance(after: fix == nil ? .milliseconds(850) : .milliseconds(2800))
        } else {
            failedCardIds.insert(item.card.id)
            phase = .wrong(expected: item.prompt.answerText, given: given, back: back(outcome, now: now))
            scheduleAdvance(after: .seconds(4))
        }
    }

    /// What to correct in an almost right answer, or nil.
    private func fix(_ match: MatchResult?, expected: String) -> String? {
        switch match {
        case let .missingWord(word): "You missed \u{201C}\(word)\u{201D}: \(expected)"
        case .otherWords: "That works, but learn: \(expected)"
        case .nearMiss: "Check the spelling: \(expected)"
        default: nil
        }
    }

    private func back(_ outcome: ReviewOutcome, now: Date) -> String {
        if outcome.after.isStopped(on: outcome.buryDay) { return "Enough for today, back tomorrow" }
        guard let at = outcome.comesBackAt else { return "Back later" }
        return "Back in \(max(1, Int((at.timeIntervalSince(now) / 60).rounded()))) min"
    }

    private func scheduleAdvance(after delay: Duration) {
        advanceTask?.cancel()
        advanceTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.advance()
        }
    }

    private func advance() {
        advanceTask?.cancel()
        text = ""
        showHint = false
        placed = []
        speaker?.stop()
        if index + 1 < total {
            index += 1
            if let bonus = currentBonus { onBonusShown(bonus) } else { _ = session.next(now: Date()) }
            questionShownAt = Date()
            phase = .asking
        } else {
            phase = .done(correct: correctCount, total: total, xp: xpTotal)
            advanceTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled, let self else { return }
                self.onFinish(.completed)
            }
        }
    }

    /// A finished state for snapshots.
    func preview(_ phase: OverlayPhase, text: String = "", index: Int = 0, placed: [Int] = []) {
        self.phase = phase
        self.text = text
        self.index = min(index, max(0, total - 1))
        self.placed = placed
    }
}
