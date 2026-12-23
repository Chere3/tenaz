import Foundation
import GRDB

/// Grades older typed answers again with today's rules and accepted variants. The better grade goes to
/// `review_log.regraded`; `rating` and the schedule stay as they were. It then recounts every card's
/// misses from the corrected log. Runs at launch after the vocabulary import, and does nothing until
/// the rules or the vocabulary change.
public enum Regrader {
    /// Raise when `AnswerMatcher`, `Grader` or `CardRecord.countAnswer` change.
    static let rulesVersion = 1
    static let metaKey = "graderFingerprint"

    public struct Report: Equatable, Sendable {
        public var checked = 0
        public var corrected = 0
        public var leeches = 0
    }

    /// nil when nothing changed since the last run.
    @discardableResult
    public static func run(vocab: [VocabEntry], in database: TenazDatabase) throws -> Report? {
        guard !vocab.isEmpty else { return nil }
        let fingerprint = fingerprint(vocab)
        let done = try database.reader.read { try String.fetchOne($0, sql: "SELECT value FROM app_meta WHERE key = ?", arguments: [metaKey]) }
        guard done != fingerprint else { return nil }
        let book = PromptBook(vocab: vocab)
        return try database.writer.write { db in
            var report = Report()
            let notes = Dictionary(uniqueKeysWithValues: try NoteRecord.fetchAll(db).map { ($0.id, $0) })
            let logs = Dictionary(grouping: try ReviewLogRecord.order(Column("ts"), Column("id")).fetchAll(db), by: \.cardId)
            for var card in try CardRecord.fetchAll(db) {
                guard let rows = logs[card.id] else { continue }
                let prompt = notes[card.noteId].flatMap { book.prompt(for: card, note: $0) }
                (card.misses, card.missesToday, card.missDay, card.easeNext, card.leech) = (0, 0, nil, false, false)
                for row in rows {
                    let better = prompt.flatMap { betterRating(row, prompt: $0) }
                    report.checked += 1
                    if better != nil { report.corrected += 1 }
                    if better?.rawValue != row.regraded {
                        try db.execute(sql: "UPDATE review_log SET regraded = ? WHERE id = ?", arguments: [better?.rawValue, row.id])
                    }
                    guard let rating = better ?? Rating(rawValue: row.rating) else { continue }
                    card.countAnswer(rating, stateBefore: row.stateBefore, day: DayBoundary.day(for: Date(unixMilliseconds: row.ts)))
                }
                if card.leech {
                    report.leeches += 1
                    card.easeNext = true // never had the easier format, even if its last answer was right
                }
                try card.update(db)
            }
            try db.execute(sql: "INSERT OR REPLACE INTO app_meta (key, value) VALUES (?, ?)", arguments: [metaKey, fingerprint])
            return report
        }
    }

    /// Only upgrades: an entry edited since the answer must not turn a right answer into a miss.
    static func betterRating(_ row: ReviewLogRecord, prompt: CardPrompt) -> Rating? {
        guard row.inputMode == .typed, prompt.type != .production, let text = row.answerText,
              let rating = Grader.rating(for: prompt, answer: .typed(text), durationMs: row.durationMs),
              rating.rawValue > row.rating else { return nil }
        return rating
    }

    static func fingerprint(_ vocab: [VocabEntry]) -> String {
        let text = vocab.sorted { $0.id < $1.id }
            .map { "\($0.id)|\($0.headword)|\($0.answer)|\(($0.accepted ?? []).joined(separator: "/"))|\(($0.almost ?? []).joined(separator: "/"))|\($0.collocations.joined(separator: "/"))" }
            .joined(separator: "\n")
        return "\(rulesVersion)-\(String(CardPrompt.stableHash(text), radix: 16))"
    }
}
