import Foundation
import TenazCore

/// Bonus exercises in a Review session. They are not FSRS cards and send no engine event (none
/// fits without counting as a review), so they move no XP, combo, streak count or progress bar.
/// Showing one logs an exposure, which keeps it out of exams for 180 days; answering it saves a
/// `bonus_result`.
extension ReviewModel {
    func showBonus(_ bonus: BonusExercise, now: Date) {
        bonusDeck?.markShown(bonus, at: now)
        typed = ""
        clock = AnswerClock(start: now)
        state.phase = .bonus(bonus, placed: [])
        refreshRemaining()
        if bonus.kind == .listen { replayBonus() }
    }

    /// Plays a listening line (only offered when its neural audio is cached).
    func replayBonus() {
        guard let bonus = state.phase.bonus, bonus.kind == .listen, let speaker else { return }
        let lines = bonus.speech
        Task { @MainActor in _ = await speaker.speak(lines) }
    }

    func chooseBonus(_ index: Int) {
        guard case let .bonus(bonus, _) = state.phase, bonus.isChoice, bonus.options.indices.contains(index) else { return }
        settleBonus(bonus, BonusResult(correct: bonus.isCorrect(choice: index), chosen: index))
    }

    /// Order: tap a chunk to add it to the sentence.
    func placeChunk(_ index: Int) {
        guard case let .bonus(bonus, placed) = state.phase, bonus.kind == .order, bonus.chunks.indices.contains(index),
              !placed.contains(index) else { return }
        clock.touch(at: .now)
        state.phase = .bonus(bonus, placed: placed + [index])
    }

    /// Order: take the last chunk back.
    func unplaceChunk() {
        guard case let .bonus(bonus, placed) = state.phase, !placed.isEmpty else { return }
        state.phase = .bonus(bonus, placed: Array(placed.dropLast()))
    }

    /// Return on an order exercise: check once every chunk is placed.
    func submitBonusOrder() {
        guard case let .bonus(bonus, placed) = state.phase, bonus.kind == .order, placed.count == bonus.chunks.count else { return }
        let built = placed.map { bonus.chunks[$0] }
        settleBonus(bonus, BonusResult(correct: bonus.isCorrect(order: built), built: built))
    }

    /// "I don't know": show the answer; nothing is scheduled, so it only costs the moment.
    func revealBonus() {
        guard case let .bonus(bonus, placed) = state.phase else { return }
        settleBonus(bonus, BonusResult(correct: false, built: placed.map { bonus.chunks[$0] }), gaveUp: true)
    }

    private func settleBonus(_ bonus: BonusExercise, _ result: BonusResult, gaveUp: Bool = false) {
        speaker?.stop()
        let now = Date.now
        bonusAt = now
        let given = result.chosen.map { bonus.options[$0] } ?? (result.built.isEmpty ? nil : result.built.joined(separator: " "))
        bonusDeck?.record(BonusResultRecord(bonus, correct: result.correct, gaveUp: gaveUp, answer: given,
                                            durationMs: clock.elapsedMs(at: now), surface: .session, at: now))
        state.phase = .bonusFeedback(bonus, result)
        guard result.correct else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.autoAdvance)
            guard !Task.isCancelled, let self, case let .bonusFeedback(shown, _) = state.phase,
                  shown.id == bonus.id, bonusAt == now else { return }
            next()
        }
    }
}
