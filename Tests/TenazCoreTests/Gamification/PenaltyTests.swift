import Testing
@testable import TenazCore

struct PenaltyTests {
    @Test func noDrainWhenResponseCostOff() throws {
        let f = try GamificationFixture()
        try f.qualifyToday()
        f.advance(days: 14)
        let s = try f.state
        #expect(s.mascot.vitality == MascotMeters.start)
        #expect(s.today.vitalityLost == 0)
        // Only the mood moves: Spirit decays 6 a day without a session, so Tena turns sad.
        #expect(s.mascot.spirit < MascotMeters.sadBelow)
        #expect(s.mood == .sad)
    }

    @Test func absenceKeepsDrainingAtAHalvingRate() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        try f.qualifyToday()
        let start = try f.state.mascot.vitality
        f.advance(days: 5) // 4 missed days: 10 + 5 + 2 + 1
        let s = try f.state
        #expect(s.welcomeBack)
        // No welcome-back gift, and penalties still count on the return day.
        #expect(s.mascot.vitality == start - 18)
        let skip = try f.engine.handle(.gateSkipped(useMercy: false))
        #expect(skip.vitalityDelta < 0)
        #expect(skip.penalty?.outcome != .waived)
    }

    @Test func absenceCostsNothingWhenResponseCostIsOff() throws {
        let f = try GamificationFixture()
        try f.qualifyToday()
        let start = try f.state.mascot.vitality
        f.advance(days: 10)
        #expect(try f.state.mascot.vitality == start)
    }

    @Test func longAbsenceStopsAtTheVitalityFloor() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        try f.qualifyToday()
        f.advance(days: 120)
        #expect(try f.state.mascot.vitality == MascotMeters.vitalityFloor)
    }

    @Test func absenceDecayHalvesWithAFloor() {
        #expect((1...6).map { PenaltyPolicy.absenceDecay(missedRun: $0) } == [-10, -5, -2, -1, -1, -1])
        #expect(PenaltyPolicy.absenceDecay(missedRun: 500) == -PenaltyPolicy.absenceDecayFloor)
    }

    @Test func fadingAsksOnceADayWhenWeakOrOverdue() {
        #expect(FadingCheck.isDue(vitality: 30, dueCount: 0, oldestOverdueHours: 0, today: 5, lastShownDay: nil))
        #expect(FadingCheck.isDue(vitality: 100, dueCount: 3, oldestOverdueHours: 30, today: 5, lastShownDay: 4))
        #expect(!FadingCheck.isDue(vitality: 100, dueCount: 3, oldestOverdueHours: 2, today: 5, lastShownDay: nil))
        #expect(!FadingCheck.isDue(vitality: 15, dueCount: 9, oldestOverdueHours: 99, today: 5, lastShownDay: 5))
        #expect(IntrusionTriggers(unlock: false).allows(.fading) == false)
    }

    @Test func missedMinimumCostsScalesUnderResponseCost() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        try f.qualifyToday()
        let before = try f.state.scales
        #expect(before >= 20)
        f.advance(days: 2) // one missed day
        #expect(try f.state.scales == before - ScalesRules.missedDayCost)
    }

    @Test func idleTimeoutIsFreeAbandonedIsNot() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        #expect(try f.engine.handle(.gateTimedOut(abandoned: false)).vitalityDelta == 0)
        #expect(try f.engine.handle(.gateTimedOut(abandoned: true)).vitalityDelta == -10)
    }

    @Test func uncorroboratedMeetingClaimIsFreeWithoutResponseCost() throws {
        let f = try GamificationFixture()
        let r = try f.engine.handle(.meetingClaimUncorroborated)
        #expect(r.vitalityDelta == 0)
        #expect(r.penalty == nil)
        #expect(try f.state.today.meetingClaims == 1)
    }

    @Test func uncorroboratedMeetingClaimCostsFromTheFirst() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        let first = try f.engine.handle(.meetingClaimUncorroborated)
        #expect(first.vitalityDelta == -3)
        #expect(try f.engine.handle(.meetingClaimUncorroborated).vitalityDelta == -3)
        #expect(try f.state.today.meetingClaims == 2)
        // A meeting found later gives it back.
        let id = try #require(first.penalty?.eventId)
        #expect(try f.engine.handle(.penaltyRefunded(eventId: id)).vitalityDelta == 3)
    }

    @Test func refundGivesThePenaltyBack() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        let start = try f.state.mascot.vitality
        let fx = try f.engine.handle(.gateSkipped(useMercy: false))
        let id = try #require(fx.penalty?.eventId)
        try f.engine.handle(.penaltyRefunded(eventId: id))
        try f.engine.handle(.penaltyRefunded(eventId: id)) // idempotent
        let s = try f.state
        #expect(s.mascot.vitality == start)
        #expect(s.today.penaltyEvents == 0)
    }

    @Test func refundGivesTheMercyTokenBack() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost)
        let fx = try f.engine.handle(.gateSkipped(useMercy: true))
        #expect(try f.state.mercyLeft == PenaltyPolicy.mercyTokensPerMonth - 1)
        try f.engine.handle(.penaltyRefunded(eventId: try #require(fx.penalty?.eventId)))
        #expect(try f.state.mercyLeft == PenaltyPolicy.mercyTokensPerMonth)
    }

    @Test func repairTaskAtSickRegrowsLimbs() throws {
        let f = try GamificationFixture()
        try f.arm(.responseCost, .repairTask)
        // Drive Tena to Sick over two days of capped skips.
        for _ in 0..<2 {
            try f.engine.handle(.gateSkipped(useMercy: false))
            try f.engine.handle(.gateSkipped(useMercy: false))
            try f.qualifyToday()
            f.advance(days: 1)
        }
        try f.engine.handle(.gateSkipped(useMercy: false))
        var s = try f.state
        #expect(s.mascot.repairActive)
        #expect(s.mood == .regenerating)
        for i in 0..<15 { try f.review("r\(i)") }
        let fx = try f.engine.handle(.productionDone(Production(refId: "repair", quality: 0.7, words: 60)))
        #expect(fx.repairCompleted)
        s = try f.state
        #expect(!s.mascot.repairActive)
        #expect(s.mascot.vitality >= MascotMeters.healedVitality)
        #expect(s.mood == .proud)
        #expect(RepairTask.limbsRegrown(reviews: 10, paragraphDone: false) == 2)
    }

    @Test func escapeRateSuggestsDisable() {
        let today = 20261115
        func events(_ rule: String, day: Int, escaped: Int, fired: Int) -> [PenaltyEventRecord] {
            (0..<escaped).map { _ in PenaltyEventRecord(ruleId: rule, ts: 0, day: day, cost: "x", outcome: .escaped) }
                + (0..<fired).map { _ in PenaltyEventRecord(ruleId: rule, ts: 0, day: day, cost: "x", outcome: .fired) }
        }
        let lastWeek = LearningDays.adding(-9, to: today)
        let thisWeek = LearningDays.adding(-2, to: today)
        let log = events("responseCost", day: lastWeek, escaped: 7, fired: 3)
            + events("responseCost", day: thisWeek, escaped: 4, fired: 1)
            + events("strictGate", day: lastWeek, escaped: 7, fired: 3) // only one bad week
            + events("strictGate", day: thisWeek, escaped: 1, fired: 4)
            + events("examStake", day: lastWeek, escaped: 6, fired: 4) // exactly 60%: not above
            + events("examStake", day: thisWeek, escaped: 6, fired: 4)
        #expect(PenaltyExperimentLog.suggestDisable(log, today: today) == ["responseCost"])
    }

    @Test func extraCardsAfterMissedDay() throws {
        let f = try GamificationFixture()
        try f.arm(.extraCards)
        try f.qualifyToday()
        f.advance(days: 2)
        _ = try f.state
        let rows = try f.engine.database.reader.read { db in
            try PenaltyEventRecord.filter(sql: "task LIKE 'extraCards%'").fetchAll(db)
        }
        #expect(rows.count == 1)
        #expect(try f.state.mascot.vitality == MascotMeters.start) // extra cards cost no Vitality
    }
}
