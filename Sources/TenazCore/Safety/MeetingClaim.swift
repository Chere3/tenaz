import Foundation

/// When "I'm in a meeting" / "Joining a call" is free: a live meeting signal at the click, or a busy
/// calendar event within ±10 minutes of it. Anything else is uncorroborated and costs from the first
/// claim (Response cost on). The claim itself always works at once; only its price depends on this.
/// A meeting found within `recheckWindow` after the click gives the cost back.
public enum MeetingClaim {
    public static let calendarWindow: TimeInterval = 10 * 60
    public static let recheckWindow: TimeInterval = 10 * 60

    /// `events` are busy, timed, not-declined calendar events; an event counts when it overlaps
    /// [now - 10 min, now + 10 min].
    public static func isCorroborated(liveMeetingSignal: Bool, events: [DateInterval], now: Date) -> Bool {
        if liveMeetingSignal { return true }
        let lo = now.addingTimeInterval(-calendarWindow), hi = now.addingTimeInterval(calendarWindow)
        return events.contains { $0.start <= hi && $0.end >= lo }
    }
}
