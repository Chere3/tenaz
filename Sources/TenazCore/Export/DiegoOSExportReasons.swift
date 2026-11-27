/// `intrusion_log.reason` is a free `String` column, so the export keeps a reason only when it is one of
/// the fixed literals the code writes: a closed set, listed in docs/diego-os-export.md. Anything else,
/// such as the interpolated "paused until 9:41 PM", is left out.
enum DiegoOSExportReasons {
    static let allowed: Set<String> = {
        var reasons: Set<String> = [
            // InterruptionPolicy.decide (the snoozed "paused until <time>" is interpolated, so it is not here)
            "camera in use", "microphone in use", "meeting app in front", "calendar event now",
            "presentation or video playing", "Focus mode on", "can't read idle time", "you're away",
            // KillSwitchState.reason
            "kill switch: DISABLE_OVERLAYS file", "kill switch: defaults key", "kill switch: hotkey (until 04:00)",
            // IntrusionDecider.decide
            "needs Calendar access or the detection-only acknowledgement", "paused", "in a meeting", "snoozed",
            "quiet hours", "daily cap reached", "too soon after the last batch", "call or chat app in front",
            "3 gates today", "less than 2 h since the last gate",
            // IntrusionCoordinator (app target)
            "exam in progress", "not now", "nothing due", "watchdog", "app quit", "screen locked", "paused 1 h",
        ]
        // IntrusionDecider's "<surface> is off" and "trigger <trigger> is off" interpolate closed enums only.
        reasons.formUnion(IntrusionSurface.allCases.map { "\($0.rawValue) is off" })
        reasons.formUnion(IntrusionTrigger.allCases.map { "trigger \($0.rawValue) is off" })
        return reasons
    }()

    static func exported(_ reason: String?) -> String? {
        guard let reason, allowed.contains(reason) else { return nil }
        return reason
    }
}
