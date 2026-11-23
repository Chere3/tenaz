/// Decides whether a "keep the display on" assertion means a presentation or video the learner is
/// watching. Browsers and chat apps hold these assertions all day (a muted tab, a call window left
/// open), so an assertion alone no longer defers: the holder must be in front and be a known
/// video/presentation app, or the front window must be fullscreen.
public enum VideoPlayback {
    public static let videoApps: Set<String> = [
        "com.apple.QuickTimePlayerX", "com.apple.iWork.Keynote", "com.microsoft.Powerpoint", "org.videolan.vlc",
        "com.colliderli.iina", "com.apple.TV", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams",
        "com.obsproject.obs-studio", "com.apple.FaceTime", "com.netflix.Netflix", "Cisco-Systems.Spark",
        "com.webex.meetingmanager",
    ]

    /// Call apps hold the assertion for the whole meeting, even while the learner is in another app
    /// (muted, listening). Safety rule: never interrupt a real meeting, so these defer from the background too.
    public static let callApps: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.apple.FaceTime",
        "Cisco-Systems.Spark", "com.webex.meetingmanager",
    ]

    /// - Parameters:
    ///   - holders: bundle ids of other processes holding a display-sleep assertion; nil when the
    ///     assertion table can't be read (stays nil, so the policy keeps deferring: fail-safe).
    ///   - frontmostFullscreen: nil when unknown, treated as not fullscreen. Real meetings are still
    ///     caught by the mic, camera, calendar and presentation-app signals; this one only covers watching.
    public static func isPlaying(holders: [String]?, frontmost: String?, frontmostFullscreen: Bool?) -> Bool? {
        guard let holders else { return nil }
        if holders.contains(where: { h in callApps.contains { h == $0 || h.hasPrefix($0 + ".") } }) { return true }
        guard !holders.isEmpty, let front = frontmost else { return false }
        if frontmostFullscreen == true { return true }
        let frontHolds = holders.contains { $0 == front || $0.hasPrefix(front + ".") } // helpers: "<app>.helper"
        return frontHolds && videoApps.contains(front)
    }
}
