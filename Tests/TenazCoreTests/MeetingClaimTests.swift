import Foundation
import Testing
@testable import TenazCore

struct MeetingClaimTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func event(startMin: Double, endMin: Double) -> DateInterval {
        DateInterval(start: now.addingTimeInterval(startMin * 60), end: now.addingTimeInterval(endMin * 60))
    }

    @Test func liveSignalCorroborates() {
        #expect(MeetingClaim.isCorroborated(liveMeetingSignal: true, events: [], now: now))
    }

    @Test func nothingFoundIsUncorroborated() {
        #expect(!MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [], now: now))
    }

    @Test func calendarEventWithinTenMinutes() {
        #expect(MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [event(startMin: 9, endMin: 40)], now: now))
        #expect(MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [event(startMin: -40, endMin: -9)], now: now))
        #expect(MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [event(startMin: -30, endMin: 30)], now: now))
    }

    @Test func calendarEventFurtherAwayDoesNotCount() {
        #expect(!MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [event(startMin: 11, endMin: 40)], now: now))
        #expect(!MeetingClaim.isCorroborated(liveMeetingSignal: false, events: [event(startMin: -40, endMin: -11)], now: now))
    }
}
