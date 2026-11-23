import Testing
@testable import TenazCore

struct OverlayTimeoutPenaltyTests {
    @Test func ignoredOverlayIsFreeWithoutResponseCost() throws {
        let f = try GamificationFixture()
        let fx = try f.engine.handle(.overlayTimedOut)
        #expect(fx.vitalityDelta == 0)
        #expect(fx.penalty == nil)
    }

    @Test func ignoredOverlayCostsLikeASkip() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        let fx = try f.engine.handle(.overlayTimedOut)
        #expect(fx.vitalityDelta == PenaltyCost.overlaySkip.vitality)
        #expect(fx.penalty?.cost == .overlayTimeout)
        #expect(fx.penalty?.outcome == .fired)
        #expect(try f.state.today.penaltyEvents == 1)
    }

    @Test func ignoredOverlaysStopAtRecoveryMode() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        for _ in 0..<PenaltyPolicy.recoveryAfterEvents { _ = try f.engine.handle(.overlayTimedOut) }
        let fourth = try f.engine.handle(.overlayTimedOut)
        #expect(fourth.vitalityDelta == 0)
        #expect(fourth.penalty?.outcome == .waived)
    }

    @Test func ignoredOverlayRefundable() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        let before = try f.state.mascot.vitality
        let fx = try f.engine.handle(.overlayTimedOut)
        _ = try f.engine.handle(.penaltyRefunded(eventId: try #require(fx.penalty?.eventId)))
        #expect(try f.state.mascot.vitality == before)
    }
}
