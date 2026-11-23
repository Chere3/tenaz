import Foundation
import GRDB

/// Saves a finished pronunciation session (once) and feeds its misses to the error ledger.
public struct PronunciationStore: Sendable {
    /// `error_ledger.category` for pronunciation misses.
    public static let category = "pronunciation"

    public let database: TenazDatabase

    public init(database: TenazDatabase) { self.database = database }

    /// `PracticeStore.finish` plus the ledger. Returns the saved row and effects.
    @discardableResult
    public func finish(_ session: PronunciationSession, engine: GamificationEngine?, now: Date = Date()) throws
        -> (session: PracticeSessionRecord, effects: GamificationEffects?) {
        let result = try PracticeStore(database: database).finish(session.record(endedAt: now), engine: engine)
        try recordMisses(session.misses, now: now)
        return result
    }

    /// One ledger row per word (`example` = `correction` = the word, so the Review "which one is right?"
    /// bonus never offers two spellings of the same word; `ruleShort` says what was heard). Links the
    /// row to the word's note when the learner has one.
    public func recordMisses(_ misses: [PronunciationAttempt.Miss], now: Date) throws {
        guard !misses.isEmpty else { return }
        let ms = now.unixMilliseconds
        try database.writer.write { db in
            for m in misses where !m.word.isEmpty {
                let noteId = try String.fetchOne(db, sql: "SELECT id FROM note WHERE lower(lemma) = ? OR lower(display) = ? LIMIT 1",
                                                 arguments: [m.word, m.word])
                try db.execute(sql: """
                    INSERT INTO error_ledger (category, example, correction, ruleShort, count, firstSeen, lastSeen, noteId)
                    VALUES (?, ?, ?, ?, 1, ?, ?, ?)
                    ON CONFLICT(category, example) DO UPDATE SET count = count + 1, lastSeen = excluded.lastSeen,
                        ruleShort = excluded.ruleShort, noteId = COALESCE(excluded.noteId, noteId)
                    """, arguments: [Self.category, m.word, m.word, "Pronunciation: \(m.reason)", ms, ms, noteId])
            }
        }
    }
}
