import CryptoKit
import Foundation
import GRDB

/// Builds the `tenaz-export/1` document for Diego OS (docs/diego-os-export.md, DECISIONS.md rule 5
/// exception). Pure and read-only: one read transaction, so every section comes from the same snapshot;
/// whatever is not in the database (clock, export id, app identity, key, stage config) comes in `Context`.
/// It selects explicit columns only and never reads a free-text one: answers, writing, prompts, notes,
/// Claude jobs, Tivra details and card content stay on the Mac. Lists are sorted by id; JSON keys are
/// sorted (`encode`), so the same database and context always give the same bytes.
public enum DiegoOSExport {
    public static let schema = "tenaz-export/1"
    /// The window of a truncated export (push.sh asks for it when the full one gzips past 20 MB).
    public static let truncatedDays = 120
    static let dayMs: Int64 = 86_400_000

    public struct Context: Sendable {
        public var exportId: String
        public var now: Date
        /// Sets `timezone` and the 04:00 learning day (`DayBoundary`) used for recovery mode.
        public var calendar: Calendar
        public var app: DiegoOSExportDocument.App
        /// HMAC key for opaque card ids; 32 random bytes that never leave the Mac.
        public var cardKey: Data
        public var stages: StageConfig
        /// Keep only events of the last `lastDays` days (`window.truncated`); nil keeps the whole history.
        public var lastDays: Int?

        public init(exportId: String, now: Date, calendar: Calendar, app: DiegoOSExportDocument.App, cardKey: Data,
                    stages: StageConfig, lastDays: Int? = nil) {
            self.exportId = exportId
            self.now = now
            self.calendar = calendar
            self.app = app
            self.cardKey = cardKey
            self.stages = stages
            self.lastDays = lastDays
        }
    }

    public static func build(_ reader: any DatabaseReader, context: Context) throws -> DiegoOSExportDocument {
        try reader.read { db in try build(db, context: context) }
    }

    /// The same, inside a read transaction the caller already holds.
    static func build(_ db: Database, context c: Context) throws -> DiegoOSExportDocument {
        try DiegoOSExportDatabase.check(db)
        let toMs = c.now.unixMilliseconds
        let since = c.lastDays.map { toMs - Int64($0) * dayMs }
        let reviews = try reviews(db, since: since, key: c.cardKey)
        let intrusions = try intrusions(db, since: since)
        let attempts = try examAttempts(db, since: since)
        let bands = try bandHistory(db, since: since)
        let writing = try writing(db, since: since)
        let ledger = try contractLedger(db, since: since)
        // A full export starts at its oldest event (or is empty at `toMs`); a truncated one at the cut.
        let oldest = [reviews.map(\.tsMs).min(), intrusions.map(\.tsMs).min(), attempts.map(\.startedAtMs).min(),
                      bands.map(\.tsMs).min(), writing.map(\.tsMs).min(), ledger.map(\.tsMs).min()].compactMap { $0 }.min()
        return DiegoOSExportDocument(
            schema: schema,
            exportId: c.exportId,
            generatedAtMs: toMs,
            timezone: c.calendar.timeZone.identifier,
            app: c.app,
            db: .init(migrations: try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier")),
            window: .init(fromMs: since ?? oldest ?? toMs, toMs: toMs, truncated: since != nil),
            counts: .init(reviews: reviews.count, intrusions: intrusions.count, examAttempts: attempts.count,
                          bandHistory: bands.count, writing: writing.count),
            reviews: reviews,
            intrusions: intrusions,
            examAttempts: attempts,
            bandHistory: bands,
            writing: writing,
            snapshot: try snapshot(db, context: c),
            contractLedger: ledger)
    }

    /// Pretty-printed UTF-8 JSON with sorted snake_case keys and unescaped slashes.
    public static func encode(_ document: DiegoOSExportDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    /// The first 128 bits of HMAC-SHA256(key, card id) in hex. Card ids embed the headword
    /// (`<deck>-<headword>:<type>`), and the vocabulary bank is public, so a plain hash would be
    /// reversible; this one is stable for one key and meaningless without it.
    static func opaqueCardId(_ cardId: String, key: Data) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(cardId.utf8), using: SymmetricKey(data: key))
        return mac.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Sections

    private static func window(_ since: Int64?) -> StatementArguments { ["since": since] }

    private static func reviews(_ db: Database, since: Int64?, key: Data) throws -> [DiegoOSExportDocument.Review] {
        try Row.fetchAll(db, sql: """
            SELECT id, ts, cardId, rating, stateBefore, stateAfter, durationMs, inputMode, surface,
                   elapsedDays, scheduledDays, appFocusOk
            FROM review_log WHERE (:since IS NULL OR ts >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            .init(id: r["id"], tsMs: r["ts"], cardId: opaqueCardId(r["cardId"], key: key), rating: r["rating"],
                  stateBefore: r["stateBefore"], stateAfter: r["stateAfter"], durationMs: r["durationMs"],
                  inputMode: r["inputMode"], surface: r["surface"], elapsedDays: r["elapsedDays"],
                  scheduledDays: r["scheduledDays"], appFocusOk: r["appFocusOk"])
        }
    }

    private static func intrusions(_ db: Database, since: Int64?) throws -> [DiegoOSExportDocument.Intrusion] {
        try Row.fetchAll(db, sql: """
            SELECT id, ts, surface, "trigger", decision, reason, outcome, durationMs
            FROM intrusion_log WHERE (:since IS NULL OR ts >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            .init(id: r["id"], tsMs: r["ts"], surface: r["surface"], trigger: r["trigger"], decision: r["decision"],
                  reason: DiegoOSExportReasons.exported(r["reason"]), outcome: r["outcome"], durationMs: r["durationMs"])
        }
    }

    /// Bands come from `band_history`, the latest row winning per attempt and skill (as `ExamStore` reads
    /// them). Scores sum only locally scored tasks: Claude-graded ones keep a NULL `scoreRaw` forever.
    private static func examAttempts(_ db: Database, since: Int64?) throws -> [DiegoOSExportDocument.ExamAttempt] {
        var overall: [String: Double] = [:]
        var skillBands: [String: [String: Double]] = [:]
        for r in try Row.fetchAll(db, sql: "SELECT attemptId, skill, band FROM band_history WHERE attemptId IS NOT NULL ORDER BY id") {
            let attempt: String = r["attemptId"]
            let skill: String = r["skill"]
            switch skill {
            case BandHistoryRecord.overall: overall[attempt] = r["band"]
            case BandHistoryRecord.publicBand: continue
            default: skillBands[attempt, default: [:]][skill] = r["band"]
            }
        }
        var scores: [String: [String: (score: Double, max: Double)]] = [:]
        for r in try Row.fetchAll(db, sql: """
            SELECT attemptId, skill, SUM(scoreRaw) AS score, SUM(scoreMax) AS max FROM exam_response
            WHERE scoreSource IN ('objective', 'wer', 'local') AND scoreRaw IS NOT NULL AND scoreMax IS NOT NULL
            GROUP BY attemptId, skill
            """) {
            let attempt: String = r["attemptId"]
            let skill: String = r["skill"]
            let score: Double = r["score"]
            let max: Double = r["max"]
            scores[attempt, default: [:]][skill] = (score, max)
        }
        return try Row.fetchAll(db, sql: """
            SELECT id, kind, startedAt, endedAt, status FROM exam_attempt
            WHERE (:since IS NULL OR startedAt >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            let id: String = r["id"]
            let bands = skillBands[id] ?? [:]
            let sums = scores[id] ?? [:]
            let sections = Set(bands.keys).union(sums.keys).sorted().map { skill in
                DiegoOSExportDocument.ExamSection(section: skill, score: sums[skill]?.score, max: sums[skill]?.max, band: bands[skill])
            }
            return .init(id: id, kind: r["kind"], startedAtMs: r["startedAt"], finishedAtMs: r["endedAt"], status: r["status"],
                         band: overall[id], sections: sections)
        }
    }

    private static func bandHistory(_ db: Database, since: Int64?) throws -> [DiegoOSExportDocument.Band] {
        try Row.fetchAll(db, sql: """
            SELECT id, ts, skill, band, kind FROM band_history WHERE (:since IS NULL OR ts >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            .init(id: r["id"], tsMs: r["ts"], skill: r["skill"], band: r["band"], source: r["kind"])
        }
    }

    /// Only the numeric `score` is pulled out of `gradeJSON` (which also holds feedback and quotes).
    private static func writing(_ db: Database, since: Int64?) throws -> [DiegoOSExportDocument.Writing] {
        try Row.fetchAll(db, sql: """
            SELECT id, ts, surface, wordCount,
                   CASE WHEN gradeStatus = 'graded' AND json_valid(gradeJSON) THEN
                       CASE WHEN json_type(gradeJSON, '$.score') IN ('integer', 'real') THEN json_extract(gradeJSON, '$.score') END
                   END AS grade
            FROM writing_entry WHERE (:since IS NULL OR ts >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            .init(id: r["id"], tsMs: r["ts"], kind: r["surface"], wordCount: r["wordCount"], grade: r["grade"])
        }
    }

    /// `penalty_event` holds the signed deltas after caps; a refunded row nets to 0 and 0, as in the app.
    private static func contractLedger(_ db: Database, since: Int64?) throws -> [DiegoOSExportDocument.LedgerEntry] {
        try Row.fetchAll(db, sql: """
            SELECT id, ts, ruleId, cost, vitality, scales, refunded FROM penalty_event
            WHERE (:since IS NULL OR ts >= :since) ORDER BY id
            """, arguments: window(since)).map { r in
            let cost: String = r["cost"]
            let refunded: Bool = r["refunded"]
            return .init(id: r["id"], tsMs: r["ts"], kind: cost == "none" ? r["ruleId"] : cost,
                         vitalityDelta: refunded ? 0 : r["vitality"], scalesDelta: refunded ? 0 : r["scales"])
        }
    }

    /// Mirrors what the app shows without settling (settling writes): the stored meters as of the
    /// app's last update, the engine's Scales balance, today's recovery rule and the public band.
    private static func snapshot(_ db: Database, context c: Context) throws -> DiegoOSExportDocument.Snapshot {
        var byState: [String: Int] = [:]
        for r in try Row.fetchAll(db, sql: "SELECT state, COUNT(*) AS n FROM card GROUP BY state") {
            let state: String = r["state"]
            let n: Int = r["n"]
            byState[state] = n
        }
        let today = DayBoundary.day(for: c.now, calendar: c.calendar)
        // Before the app's first settle there is no row yet; it would start from these defaults.
        let fresh = MascotStateRecord(now: c.now.unixMilliseconds, today: today, yesterday: today)
        let stage = try Int.fetchOne(db, sql: "SELECT stage FROM mascot_state WHERE id = 1") ?? fresh.stage
        let vitality = try Int.fetchOne(db, sql: "SELECT vitality FROM mascot_state WHERE id = 1") ?? fresh.vitality
        let penaltyEvents = try Int.fetchOne(db, sql: "SELECT penaltyEvents FROM day_stat WHERE day = ?", arguments: [today]) ?? 0
        return .init(
            cardsByState: .init(new: byState[CardStatus.new.rawValue] ?? 0, learning: byState[CardStatus.learning.rawValue] ?? 0,
                                review: byState[CardStatus.review.rawValue] ?? 0, relearning: byState[CardStatus.relearning.rawValue] ?? 0),
            masteredWords: try ReviewStore.learningSnapshot(db, now: c.now, stages: c.stages).masteredNotes,
            stage: .init(index: stage, name: c.stages.name(of: stage)),
            vitality: vitality,
            scales: try GamificationEngine.scalesBalance(db),
            recoveryMode: PenaltyPolicy.Day(penaltyEvents: penaltyEvents).recoveryMode,
            verifiedBand: try ExamStore.publicBand(db))
    }
}
