/// "Tena is fading" (absence decay, DECISIONS): once a learning day, when Tena is weak or reviews
/// are overdue, the next unlock asks for a 5-card review batch on the word-overlay surface instead
/// of the usual 3. It goes through the same `IntrusionDecider` pipeline (kill switch, pause,
/// meetings, quiet hours, caps) and keeps the overlay's hatches; skipping it is priced as an overlay skip.
public enum FadingCheck {
    public static let reviewsAsked = 5
    /// Fading starts where Tena turns sick.
    public static let lowVitalityAtOrBelow = MascotMeters.sickAtOrBelow
    /// Overdue reviews count once the oldest is this late (the Nagging threshold).
    public static let overdueAfterHours = MoodResolver.naggingAfterOverdueHours

    /// Whether today's fading batch should be asked for. `lastShownDay` is the learning day it last reached the screen.
    public static func isDue(vitality: Int, dueCount: Int, oldestOverdueHours: Double, today: Int, lastShownDay: Int?) -> Bool {
        guard lastShownDay != today else { return false }
        if vitality <= lowVitalityAtOrBelow { return true }
        return dueCount > 0 && oldestOverdueHours >= overdueAfterHours
    }
}
