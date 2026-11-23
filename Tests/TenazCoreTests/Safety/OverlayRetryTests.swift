import Foundation
import Testing
@testable import TenazCore

struct OverlayRetryTests {
    @Test func dueAfterTenMinutesOrTheGap() {
        let t = IntrusionFixture.now
        #expect(OverlayRetry.due(timedOutAt: t, gapMinutes: 5) == t.addingTimeInterval(600))
        #expect(OverlayRetry.due(timedOutAt: t, gapMinutes: 40) == t.addingTimeInterval(2400))
    }

    @Test func noInputWhileShownIsWalkedAway() {
        #expect(OverlayRetry.walkedAway(idleSeconds: 95, onScreenSeconds: 90))
        #expect(!OverlayRetry.walkedAway(idleSeconds: 12, onScreenSeconds: 90))
    }

    @Test func retryComesBackAsPoster() {
        var settings = IntrusionFixture.armed
        settings.overlayMode = .sticker
        #expect(IntrusionFixture.decide(IntrusionFixture.request(settings: settings)) == .show(.sticker))
        #expect(IntrusionFixture.decide(IntrusionFixture.request(settings: settings) { $0.retry = true }) == .show(.poster))
    }

    @Test func retryStaysStickerWithChatInFront() {
        let r = IntrusionFixture.request { $0.retry = true; $0.callOrChatFrontmost = true }
        #expect(IntrusionFixture.decide(r) == .show(.sticker))
    }

    @Test func retryStillRespectsCapsAndPolicy() {
        let now = IntrusionFixture.now
        let soon = IntrusionFixture.request { $0.retry = true; $0.history = IntrusionHistory(shown: [now.addingTimeInterval(-600)]) }
        #expect(IntrusionFixture.decide(soon) == .deferred("too soon after the last batch"))
        var s = IntrusionFixture.armed
        s.overlaysPerDay = 1
        let capped = IntrusionFixture.request(settings: s) { $0.retry = true; $0.history = IntrusionHistory(shown: [now.addingTimeInterval(-7200)]) }
        #expect(IntrusionFixture.decide(capped) == .deferred("daily cap reached"))
        let meeting = IntrusionFixture.request { $0.retry = true; $0.meetingUntil = now.addingTimeInterval(60) }
        #expect(IntrusionFixture.decide(meeting) == .deny("in a meeting"))
    }
}
