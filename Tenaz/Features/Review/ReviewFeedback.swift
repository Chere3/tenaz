import Foundation

/// The result shown right after an answer (tier S on right, the penalty tier on wrong).
struct ReviewFeedback: Equatable {
    var correct: Bool
    /// One letter off: graded Hard, shown as right with a spelling note.
    var nearMiss = false
    /// Recall phrases: the small word that was missing. Graded Hard, shown as right with that word.
    var missingWord: String?
    /// Good English, but not what the card teaches. Graded Hard, shown as right with the target.
    var otherWords = false
    /// Missed too often today: the card is done until tomorrow.
    var stopped = false
    /// Choice cards: the option the learner picked.
    var chosenOption: Int?
    /// Typed cards: what the learner typed.
    var typed = ""
    var xp = 0
    /// When the card comes back in this session ("Back in 1 min"), nil if not today.
    var backIn: TimeInterval?
    var combo = 0

    /// Right, with something to fix.
    var almost: Bool { nearMiss || missingWord != nil || otherWords }

    var backInText: String {
        if stopped { return "Back tomorrow" }
        guard let backIn else { return "Back later" }
        let minutes = max(1, Int((backIn / 60).rounded()))
        return "Back in \(minutes) min"
    }
}
