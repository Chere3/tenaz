import Foundation

/// An overlay that timed out ignored comes back once, as a poster, about 10 minutes later. The
/// minimum gap between batches is a safety cap, so the return is never earlier than the gap allows;
/// the return itself goes through the whole decision pipeline (kill switch, meetings, caps).
public enum OverlayRetry {
    public static let delayMinutes = 10.0

    /// When the batch that timed out at `timedOutAt` may come back.
    public static func due(timedOutAt: Date, gapMinutes: Int) -> Date {
        timedOutAt.addingTimeInterval(max(delayMinutes, Double(gapMinutes)) * 60)
    }

    /// No input at all while the batch was up: the learner was away, so the timeout is free (like the
    /// gate's `timeoutIdle`) but the batch is still owed.
    public static func walkedAway(idleSeconds: Double, onScreenSeconds: Double) -> Bool {
        idleSeconds >= onScreenSeconds
    }
}
