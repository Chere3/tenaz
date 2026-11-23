import Foundation

/// The Contract's "Fun-app speed bump" (PLAN F10): after 20:00, while today's minimum is not done
/// and a fun app is frontmost, the 3-word sticker appears over it, at most every 10 minutes. It only
/// asks for a `.funAppSpeedBump` overlay; the normal `IntrusionDecider` pipeline (kill switch, pause,
/// meetings, quiet hours, signals, daily caps) still decides whether anything reaches the screen.
/// It never hides or quits the app.
public enum FunAppSpeedBump {
    public static let deadlineMinute = 20 * 60
    public static let everyMinutes = 10.0

    public static func isDue(ruleActive: Bool, now: Date, minimumDone: Bool, frontmostBundleId: String?,
                             funApps: Set<String>, lastShown: Date?, calendar: Calendar = .current) -> Bool {
        guard ruleActive, !minimumDone, let id = frontmostBundleId, funApps.contains(id) else { return false }
        let c = calendar.dateComponents([.hour, .minute], from: now)
        guard (c.hour ?? 0) * 60 + (c.minute ?? 0) >= deadlineMinute else { return false }
        if let lastShown, now.timeIntervalSince(lastShown) < everyMinutes * 60 { return false }
        return true
    }
}

/// `Content/funapps.json`: the bundle ids the speed bump watches. Browsers are not fun apps.
public struct FunAppList: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var id: String
        public var label: String
    }

    public var apps: [Entry]

    public init(apps: [Entry] = []) { self.apps = apps }

    public var bundleIds: Set<String> { Set(apps.map(\.id)) }

    public static func load(from url: URL) throws -> FunAppList {
        FunAppList(apps: try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url)))
    }
}
