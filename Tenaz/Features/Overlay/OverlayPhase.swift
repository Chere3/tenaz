/// What the overlay card shows right now.
enum OverlayPhase: Equatable {
    /// Waiting for the answer.
    case asking
    /// Remembered: green, "+XP", Tena blinks. Moves on by itself.
    /// `fix` is what to correct when the answer was almost right.
    case correct(xp: Int, fix: String? = nil)
    /// Forgotten: red, the right answer big, their answer struck through, when it comes `back`.
    case wrong(expected: String, given: String, back: String = "Back in 1 min")
    /// The batch is over (3 of 3 stamp).
    case done(correct: Int, total: Int, xp: Int)
}
