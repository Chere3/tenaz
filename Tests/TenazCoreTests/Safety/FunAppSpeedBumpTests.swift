import Foundation
import Testing
@testable import TenazCore

struct FunAppSpeedBumpTests {
    static let apps: Set<String> = ["com.hnc.Discord"]
    static let evening = IntrusionFixture.date(2, 20, 30)

    static func due(active: Bool = true, at now: Date = evening, done: Bool = false, front: String? = "com.hnc.Discord",
                    last: Date? = nil) -> Bool {
        FunAppSpeedBump.isDue(ruleActive: active, now: now, minimumDone: done, frontmostBundleId: front, funApps: apps,
                              lastShown: last, calendar: IntrusionFixture.calendar)
    }

    @Test func firesAfterTheDeadlineOverAFunApp() {
        #expect(Self.due())
        #expect(Self.due(at: IntrusionFixture.date(2, 20, 0)))
    }

    @Test func eachConditionCanStopIt() {
        #expect(!Self.due(active: false))
        #expect(!Self.due(at: IntrusionFixture.date(2, 19, 59)))
        #expect(!Self.due(done: true))
        #expect(!Self.due(front: "com.apple.Safari"))
        #expect(!Self.due(front: nil))
    }

    @Test func atMostEveryTenMinutes() {
        #expect(!Self.due(last: Self.evening.addingTimeInterval(-599)))
        #expect(Self.due(last: Self.evening.addingTimeInterval(-600)))
    }

    @Test func alwaysASticker() {
        var s = IntrusionFixture.armed
        s.overlayMode = .poster
        let r = IntrusionFixture.request(settings: s) { $0.trigger = .funAppSpeedBump; $0.retry = true }
        #expect(IntrusionFixture.decide(r) == .show(.sticker))
    }

    @Test func pipelineStillWins() {
        let now = IntrusionFixture.now
        let off = IntrusionFixture.request { $0.trigger = .funAppSpeedBump; $0.settings.overlaysEnabled = false }
        #expect(IntrusionFixture.decide(off) == .deny("overlay is off"))
        let meeting = IntrusionFixture.request { $0.trigger = .funAppSpeedBump; $0.meetingUntil = now.addingTimeInterval(60) }
        #expect(IntrusionFixture.decide(meeting) == .deny("in a meeting"))
        let paused = IntrusionFixture.request { $0.trigger = .funAppSpeedBump; $0.pausedUntil = now.addingTimeInterval(60) }
        #expect(IntrusionFixture.decide(paused) == .deny("paused"))
        var s = IntrusionFixture.armed
        s.overlaysPerDay = 1
        let capped = IntrusionFixture.request(settings: s) {
            $0.trigger = .funAppSpeedBump; $0.history = IntrusionHistory(shown: [now.addingTimeInterval(-7200)])
        }
        #expect(IntrusionFixture.decide(capped) == .deferred("daily cap reached"))
    }

    @Test func bundledListDecodes() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Content/funapps.json").standardized
        let list = try FunAppList.load(from: url)
        #expect(list.bundleIds.contains("com.hnc.Discord"))
        #expect(list.bundleIds.contains("dev.vencord.vesktop"))
        #expect(list.apps.count == 7)
    }
}
