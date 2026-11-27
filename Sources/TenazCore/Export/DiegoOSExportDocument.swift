import Foundation

/// The `tenaz-export/1` document that Diego OS ingests (docs/diego-os-export.md). It carries only
/// opaque ids, enum raw values, numbers and timestamps. An optional field is left out when Tenaz has
/// no value for it: never `null`, never a made-up 0. Properties are camelCase here; the JSON keys are
/// their snake_case form (`DiegoOSExport.encode`).
public struct DiegoOSExportDocument: Encodable, Equatable, Sendable {
    public struct App: Encodable, Equatable, Sendable {
        public var bundleId: String
        /// `CFBundleShortVersionString` of the installed app; absent when its Info.plist can't be read.
        public var version: String?
        /// `CFBundleVersion` of the installed app; absent when its Info.plist can't be read.
        public var build: String?
        /// `release` or `dev`.
        public var variant: String

        public init(bundleId: String, version: String?, build: String?, variant: String) {
            self.bundleId = bundleId
            self.version = version
            self.build = build
            self.variant = variant
        }
    }

    public struct DatabaseInfo: Encodable, Equatable, Sendable {
        /// Applied GRDB migration identifiers (`grdb_migrations`), sorted.
        public var migrations: [String]
    }

    public struct Window: Encodable, Equatable, Sendable {
        public var fromMs: Int64
        public var toMs: Int64
        public var truncated: Bool
    }

    /// Lengths of the five event lists, in the contract's order.
    public struct Counts: Encodable, Equatable, Sendable {
        public var reviews: Int
        public var intrusions: Int
        public var examAttempts: Int
        public var bandHistory: Int
        public var writing: Int
    }

    /// One `review_log` row. `answerText` is never read.
    public struct Review: Encodable, Equatable, Sendable {
        public var id: Int64
        public var tsMs: Int64
        /// HMAC of the card id (`DiegoOSExport.opaqueCardId`): real ids contain the headword.
        public var cardId: String
        public var rating: Int
        public var stateBefore: String
        public var stateAfter: String
        public var durationMs: Int
        public var inputMode: String
        public var surface: String
        public var elapsedDays: Double
        public var scheduledDays: Double
        public var appFocusOk: Bool?
    }

    /// One `intrusion_log` row.
    public struct Intrusion: Encodable, Equatable, Sendable {
        public var id: Int64
        public var tsMs: Int64
        public var surface: String
        public var trigger: String
        public var decision: String
        /// Only one of the fixed literals in `DiegoOSExportReasons`; anything else is left out.
        public var reason: String?
        public var outcome: String
        public var durationMs: Int?
    }

    /// One `exam_attempt` row with its bands.
    public struct ExamAttempt: Encodable, Equatable, Sendable {
        public var id: String
        public var kind: String
        public var startedAtMs: Int64
        public var finishedAtMs: Int64?
        public var status: String
        /// The attempt's overall band (its latest `overall` row); absent until every grade is in.
        public var band: Double?
        /// One entry per skill, sorted by name.
        public var sections: [ExamSection]
    }

    /// One skill of an attempt.
    public struct ExamSection: Encodable, Equatable, Sendable {
        /// An `ExamSkill` raw value.
        public var section: String
        /// Sum of the locally scored tasks (objective, WER, empty answer); absent when the skill only
        /// had Claude-graded tasks, which never store a score.
        public var score: Double?
        public var max: Double?
        /// The skill's latest band row for this attempt.
        public var band: Double?
    }

    /// One `band_history` row.
    public struct Band: Encodable, Equatable, Sendable {
        public var id: Int64
        public var tsMs: Int64
        public var skill: String
        public var band: Double
        /// `band_history.kind`: the exam kind, or `promotion`.
        public var source: String
    }

    /// One `writing_entry` row. Its text, prompt and feedback are never read.
    public struct Writing: Encodable, Equatable, Sendable {
        public var id: Int64
        public var tsMs: Int64
        /// `writing_entry.surface`: gate, write or exam.
        public var kind: String
        public var wordCount: Int
        /// The 0-5 rubric score of a graded entry.
        public var grade: Double?
    }

    public struct CardsByState: Encodable, Equatable, Sendable {
        public var new: Int
        public var learning: Int
        public var review: Int
        public var relearning: Int
    }

    public struct Stage: Encodable, Equatable, Sendable {
        public var index: Int
        public var name: String
    }

    /// Current state, computed the way the app computes it.
    public struct Snapshot: Encodable, Equatable, Sendable {
        public var cardsByState: CardsByState
        public var masteredWords: Int
        public var stage: Stage
        public var vitality: Int
        public var scales: Int
        public var recoveryMode: Bool
        /// The public band (`ExamStore.publicBand`); absent before the placement test.
        public var verifiedBand: Double?
    }

    /// One `penalty_event` row with the deltas the app nets it to (0 and 0 once refunded).
    public struct LedgerEntry: Encodable, Equatable, Sendable {
        public var id: Int64
        public var tsMs: Int64
        /// The `PenaltyCost` raw value, or the rule kind when the cost is `none`.
        public var kind: String
        public var vitalityDelta: Int
        public var scalesDelta: Int
    }

    public var schema: String
    public var exportId: String
    public var generatedAtMs: Int64
    public var timezone: String
    public var app: App
    public var db: DatabaseInfo
    public var window: Window
    public var counts: Counts
    public var reviews: [Review]
    public var intrusions: [Intrusion]
    public var examAttempts: [ExamAttempt]
    public var bandHistory: [Band]
    public var writing: [Writing]
    public var snapshot: Snapshot
    public var contractLedger: [LedgerEntry]
}
