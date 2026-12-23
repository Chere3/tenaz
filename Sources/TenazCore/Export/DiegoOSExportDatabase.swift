import Foundation
import GRDB

/// How the exporter touches `tenaz.sqlite`: a read-only connection (`SQLITE_OPEN_READONLY` plus
/// `query_only`), one read transaction, then close. It never writes, migrates or vacuums, and it never
/// constructs `TenazDatabase` (whose init migrates). A locked database, or one an app is still
/// migrating, fails with an error and the next hourly run tries again.
enum DiegoOSExportDatabase {
    /// The migrations that create every table and column the export reads.
    static let requiredMigrations = ["v1_base", "v2_scheduling", "v2_gamification", "exams_v1", GradingSchema.migration]

    /// The subset of the schema the export reads (like `TivraReader.expectedSchema`).
    static let requiredColumns: [String: [String]] = [
        "review_log": ["id", "ts", "cardId", "rating", "stateBefore", "stateAfter", "durationMs", "inputMode", "surface",
                       "elapsedDays", "scheduledDays", "appFocusOk", "regraded"],
        "intrusion_log": ["id", "ts", "surface", "trigger", "decision", "reason", "outcome", "durationMs"],
        "exam_attempt": ["id", "kind", "startedAt", "endedAt", "status"],
        "exam_response": ["attemptId", "skill", "scoreRaw", "scoreMax", "scoreSource"],
        "band_history": ["id", "ts", "attemptId", "kind", "skill", "band"],
        "writing_entry": ["id", "ts", "surface", "wordCount", "gradeStatus", "gradeJSON"],
        "penalty_event": ["id", "ts", "ruleId", "cost", "vitality", "scales", "refunded"],
        "card": ["id", "noteId", "type", "state", "stability"],
        "mascot_state": ["id", "stage", "vitality"],
        "scales_event": ["amount"],
        "day_stat": ["day", "penaltyEvents"],
    ]

    /// Runs `body` in one read transaction (one consistent snapshot) on a read-only connection that
    /// is closed before this returns. A missing file is an error, never created.
    static func read<T>(at url: URL, _ body: (Database) throws -> T) throws -> T {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw DiegoOSExportError.databaseUnavailable("no database at \(url.path)")
        }
        var config = Configuration()
        config.readonly = true
        config.busyMode = .timeout(5)
        config.prepareDatabase { db in try db.execute(sql: "PRAGMA query_only = 1") }
        do {
            let queue = try DatabaseQueue(path: url.path, configuration: config)
            defer { try? queue.close() }
            return try queue.read(body)
        } catch let error as DatabaseError {
            throw DiegoOSExportError(error)
        }
    }

    /// Throws `schemaNotReady` unless every required migration and column is there. Each GRDB
    /// migration commits with its `grdb_migrations` row, so a missing one means an older app or a
    /// migration still running; newer migrations this build doesn't know are fine.
    static func check(_ db: Database) throws {
        guard try db.tableExists("grdb_migrations") else { throw DiegoOSExportError.schemaNotReady("no grdb_migrations table") }
        let applied = Set(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
        if let missing = requiredMigrations.first(where: { !applied.contains($0) }) {
            throw DiegoOSExportError.schemaNotReady("migration \(missing) not applied")
        }
        for table in requiredColumns.keys.sorted() {
            guard try db.tableExists(table) else { throw DiegoOSExportError.schemaNotReady("no table \(table)") }
            let present = Set(try db.columns(in: table).map(\.name))
            if let column = requiredColumns[table]?.first(where: { !present.contains($0) }) {
                throw DiegoOSExportError.schemaNotReady("no column \(table).\(column)")
            }
        }
    }
}
