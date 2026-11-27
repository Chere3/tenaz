import Foundation
import GRDB
import Testing
@testable import TenazCore

/// The `tenaz-export/1` builder: exact output, privacy and the contract mapping (docs/diego-os-export.md).
struct DiegoOSExportTests {
    typealias Fixture = DiegoOSExportFixture

    private func json(_ database: TenazDatabase, lastDays: Int? = nil) throws -> Data {
        try DiegoOSExport.encode(DiegoOSExport.build(database.reader, context: Fixture.context(lastDays: lastDays)))
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Golden

    /// Same database + same context = these exact bytes (sorted keys, lists by id). On a mismatch the
    /// actual output is left in the temporary folder for a diff.
    @Test func fixtureMatchesTheGoldenFile() throws {
        let actual = try json(Fixture.inMemory())
        if actual != (try? Data(contentsOf: Fixture.golden)) {
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("diego-os-export-actual.json")
            try actual.write(to: out)
            Issue.record("export differs from \(Fixture.golden.lastPathComponent); actual output written to \(out.path)")
        }
    }

    @Test func buildIsDeterministic() throws {
        let database = try Fixture.inMemory()
        #expect(try json(database) == json(database))
    }

    // MARK: Privacy

    /// Every free-text column of the fixture holds a sentinel; none may reach the JSON.
    @Test func noSentinelReachesTheExport() throws {
        let text = String(decoding: try json(Fixture.inMemory()), as: UTF8.self)
        #expect(!text.contains("SENTINEL"))
        for sentinel in Fixture.sentinels { #expect(!text.contains(sentinel), "\(sentinel) leaked") }
        // Raw card ids embed the headword: only their HMAC goes out.
        #expect(!text.contains("deck-"))
    }

    @Test func cardIdsAreOpaqueAndStablePerKey() {
        let id = DiegoOSExport.opaqueCardId("deck-steady-pace:L", key: Fixture.key)
        #expect(id.count == 32 && id.allSatisfy(\.isHexDigit))
        #expect(id == DiegoOSExport.opaqueCardId("deck-steady-pace:L", key: Fixture.key))
        #expect(id != DiegoOSExport.opaqueCardId("deck-steady-pace:C", key: Fixture.key))
        #expect(id != DiegoOSExport.opaqueCardId("deck-steady-pace:L", key: Data(repeating: 7, count: 32)))
    }

    @Test func onlyClosedReasonsAreExported() {
        #expect(DiegoOSExportReasons.exported("camera in use") == "camera in use")
        #expect(DiegoOSExportReasons.exported("trigger appSwitch is off") == "trigger appSwitch is off")
        #expect(DiegoOSExportReasons.exported("gate is off") == "gate is off")
        #expect(DiegoOSExportReasons.exported(KillSwitchState(fileFlag: true).reason(at: Fixture.now)) != nil)
        #expect(DiegoOSExportReasons.exported("paused until 9:41 PM") == nil)
        #expect(DiegoOSExportReasons.exported("") == nil)
        #expect(DiegoOSExportReasons.exported(nil) == nil)
    }

    // MARK: Contract mapping

    @Test func sectionsAreSkillsWithLocalScoresAndLatestBands() throws {
        let document = try DiegoOSExport.build(Fixture.inMemory().reader, context: Fixture.context())
        let attempt = try #require(document.examAttempts.first)
        #expect(attempt.band == 4.0)
        #expect(attempt.sections.map(\.section) == ["grammar", "reading", "speaking", "writing"])
        let writing = try #require(attempt.sections.last)
        // Claude-graded only: no score, and the later of its two band rows.
        #expect(writing.score == nil && writing.max == nil && writing.band == 3.5)
        #expect(attempt.sections[1] == .init(section: "reading", score: 3, max: 4, band: 4.0))
    }

    @Test func ledgerNetsRefundsAndNamesTaskRowsByRule() throws {
        let ledger = try DiegoOSExport.build(Fixture.inMemory().reader, context: Fixture.context()).contractLedger
        #expect(ledger.map(\.kind) == ["missedMinimum", "overlaySkip", "extraCards"])
        #expect(ledger.map(\.vitalityDelta) == [-10, 0, 0])
        #expect(ledger.map(\.scalesDelta) == [-20, 0, 0])
    }

    @Test func lastDaysTruncatesEveryListToTheWindow() throws {
        let document = try DiegoOSExport.build(Fixture.inMemory().reader, context: Fixture.context(lastDays: 2))
        let since = Fixture.nowMs - 2 * 86_400_000
        #expect(document.window == .init(fromMs: since, toMs: Fixture.nowMs, truncated: true))
        #expect(document.reviews.map(\.id) == [5, 6])
        #expect(document.intrusions.isEmpty && document.examAttempts.isEmpty && document.bandHistory.isEmpty)
        #expect(document.writing.map(\.id) == [1])
        #expect(document.contractLedger.count == 3)
        #expect(document.counts == .init(reviews: 2, intrusions: 0, examAttempts: 0, bandHistory: 0, writing: 1))
        // The snapshot is today's state either way.
        #expect(document.snapshot.masteredWords == 1)
    }

    // MARK: Empty and unready databases

    /// A fresh install: migrated, no rows (not even the mascot), lists empty, no crash.
    @Test func emptyDatabaseExportsEmptyLists() throws {
        let document = try DiegoOSExport.build(Fixture.inMemory(seeded: false).reader, context: Fixture.context())
        #expect(document.reviews.isEmpty && document.intrusions.isEmpty && document.examAttempts.isEmpty)
        #expect(document.bandHistory.isEmpty && document.writing.isEmpty && document.contractLedger.isEmpty)
        #expect(document.counts == .init(reviews: 0, intrusions: 0, examAttempts: 0, bandHistory: 0, writing: 0))
        #expect(document.window == .init(fromMs: Fixture.nowMs, toMs: Fixture.nowMs, truncated: false))
        #expect(document.snapshot == .init(cardsByState: .init(new: 0, learning: 0, review: 0, relearning: 0), masteredWords: 0,
                                           stage: .init(index: 0, name: "Egg"), vitality: MascotMeters.start, scales: 0,
                                           recoveryMode: false, verifiedBand: nil))
        #expect(!document.db.migrations.isEmpty)
        let encoded = try object(DiegoOSExport.encode(document))
        #expect((encoded["snapshot"] as? [String: Any])?["verified_band"] == nil)
    }

    @Test func missingMigrationIsNotReady() throws {
        let queue = try DatabaseQueue()
        try Migrations.migrator().migrate(queue, upTo: "v2_scheduling")
        #expect(throws: DiegoOSExportError.schemaNotReady("migration v2_gamification not applied")) {
            try DiegoOSExport.build(queue, context: Fixture.context())
        }
    }
}
