import Foundation
import GRDB
@testable import TenazCore

/// A synthetic Tenaz database for the Diego OS export: 3 days of reviews, 2 intrusions, 1 placement
/// attempt, 1 writing entry, a mascot, Scales and three Contract events. Every free-text column holds a
/// sentinel (`SENTINEL_…`), and the card ids embed one the way real ids embed the headword, so a test
/// can prove that none of it reaches the JSON. Nothing here comes from a real database.
enum DiegoOSExportFixture {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let golden = root.appendingPathComponent("Tests/TenazCoreTests/Fixtures/diego-os-export-golden.json")
    static let stagesURL = root.appendingPathComponent("Content/config/stages.json")

    /// 2026-01-08 12:00 in Mexico City (UTC-6): learning day 20260108.
    static let now = Date(timeIntervalSince1970: 1_767_895_200)
    static let day1: Int64 = 1_767_625_200_000 // 2026-01-05 09:00 local
    static let day2 = day1 + 86_400_000
    static let day3 = day2 + 86_400_000
    static let nowMs: Int64 = 1_767_895_200_000
    static let attemptId = "4f6c2a10-5d1e-4b7a-9c3e-2a8b7d6e5f40"
    /// Synthetic key: bytes 1...32.
    static let key = Data((1 ... 32).map { UInt8($0) })
    static var keyHex: String { key.map { String(format: "%02x", $0) }.joined() }

    static let sentinels = [
        "SENTINEL_ANSWER_7f3a", "SENTINEL_CARD_9c1d", "SENTINEL_GLOSS_4e7b", "SENTINEL_EXAMPLE_EN_8d21", "SENTINEL_EXAMPLE_ES_3f90",
        "SENTINEL_TAG_6a55", "SENTINEL_SOURCE_REF_0c3e", "SENTINEL_WRITING_5c8e", "SENTINEL_PROMPT_0e9d", "SENTINEL_FEEDBACK_6d6d",
        "SENTINEL_QUOTE_2b6d", "SENTINEL_SPAN_4a4a", "SENTINEL_CORRECTION_8e8e", "SENTINEL_RULE_9f9f", "SENTINEL_CONNECTOR_1f1f",
        "SENTINEL_EXAM_ANSWER_93ab", "SENTINEL_PROGRESS_NOTE_77aa", "SENTINEL_TIVRA_6c1f", "SENTINEL_TIVRA_DETAIL_4b4b",
        "SENTINEL_ITEM_5d5d", "SENTINEL_CLAUDE_PROMPT_3c3c", "SENTINEL_CLAUDE_RESULT_5e5e", "SENTINEL_CLAUDE_ERROR_7a7a",
        "SENTINEL_LEDGER_EXAMPLE_1c1c", "SENTINEL_LEDGER_CORRECTION_2d2d", "SENTINEL_TRANSCRIPT_8c8c", "SENTINEL_READING_NOTE_6e6e",
        "SENTINEL_PLAN_CUE_0a0a", "SENTINEL_PLAN_ACTION_0b0b", "SENTINEL_WEEKLY_ANSWER_0d0d", "SENTINEL_QUEST_TITLE_0f0f",
        "SENTINEL_ABANDON_REASON_1e1e", "SENTINEL_RULE_PARAMS_2f2f", "SENTINEL_TASK_3a3a", "SENTINEL_META_4c4c",
        "SENTINEL_REASON_5b2e", "SENTINEL_HOLDER_6b6b", "SENTINEL_BUNDLE_7c7c",
    ]

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Mexico_City")!
        return calendar
    }

    static func context(lastDays: Int? = nil) throws -> DiegoOSExport.Context {
        DiegoOSExport.Context(
            exportId: "3f2a6c1e-8b4d-4e7f-9a10-5c6d7e8f9a0b", now: now, calendar: calendar,
            app: .init(bundleId: "com.chere3.tenaz", version: "0.1.0", build: "1", variant: "release"),
            cardKey: key, stages: try StageConfig.load(from: stagesURL), lastDays: lastDays)
    }

    static func inMemory(seeded: Bool = true) throws -> TenazDatabase {
        let database = try TenazDatabase.inMemory()
        if seeded { try database.writer.write(seed) }
        return database
    }

    /// A fresh folder; the caller decides what database goes in it.
    static func folder(_ name: String = "tenaz-export") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func seed(_ db: Database) throws {
        let sql = """
        INSERT INTO note (id, kind, display, lemma, glossEs, exampleEn, exampleEs, cefr, tags, source, sourceRef) VALUES
          ('deck-SENTINEL_CARD_9c1d', 'word', 'SENTINEL_CARD_9c1d', 'SENTINEL_CARD_9c1d', 'SENTINEL_GLOSS_4e7b',
           'SENTINEL_EXAMPLE_EN_8d21', 'SENTINEL_EXAMPLE_ES_3f90', 'B2', '["SENTINEL_TAG_6a55"]', 'tenaz', 'SENTINEL_SOURCE_REF_0c3e'),
          ('deck-steady-pace', 'chunk', 'steady pace', 'steady pace', 'ritmo constante', 'Keep a steady pace.',
           'Mantén un ritmo constante.', 'B1', '[]', 'tenaz', 'deck-steady-pace');
        INSERT INTO card (id, noteId, type, state, due, stability, difficulty, reps, desiredRetention) VALUES
          ('deck-SENTINEL_CARD_9c1d:L', 'deck-SENTINEL_CARD_9c1d', 'L', 'review', \(nowMs + 20 * 86_400_000), 30.0, 4.5, 3, 0.9),
          ('deck-SENTINEL_CARD_9c1d:R', 'deck-SENTINEL_CARD_9c1d', 'R', 'learning', \(day1 + 600_000), 0.4, 6.0, 1, 0.9),
          ('deck-SENTINEL_CARD_9c1d:C', 'deck-SENTINEL_CARD_9c1d', 'C', 'new', \(day1), NULL, NULL, 0, 0.9),
          ('deck-steady-pace:L', 'deck-steady-pace', 'L', 'relearning', \(day3 + 600_000), 2.5, 7.0, 2, 0.9),
          ('deck-steady-pace:C', 'deck-steady-pace', 'C', 'new', \(day1), NULL, NULL, 0, 0.9);
        INSERT INTO review_log (id, cardId, ts, rating, stateBefore, stateAfter, elapsedDays, scheduledDays, durationMs,
                                inputMode, surface, answerText, appFocusOk) VALUES
          (1, 'deck-SENTINEL_CARD_9c1d:L', \(day1), 3, 'new', 'learning', 0.0, 0.0, 4200, 'typed', 'session', 'SENTINEL_ANSWER_7f3a', NULL),
          (2, 'deck-SENTINEL_CARD_9c1d:R', \(day1 + 60_000), 1, 'new', 'learning', 0.0, 0.0, 6100, 'choice', 'overlay', '2', 1),
          (3, 'deck-SENTINEL_CARD_9c1d:L', \(day2), 3, 'learning', 'review', 1.0, 1.0, 3900, 'typed', 'session', 'SENTINEL_ANSWER_7f3a', NULL),
          (4, 'deck-steady-pace:L', \(day2 + 120_000), 3, 'new', 'learning', 0.0, 0.0, 5000, 'typed', 'gate', 'SENTINEL_ANSWER_7f3a', NULL),
          (5, 'deck-SENTINEL_CARD_9c1d:L', \(day3), 4, 'review', 'review', 1.0, 2.5, 2500, 'typed', 'overlay', 'SENTINEL_ANSWER_7f3a', NULL),
          (6, 'deck-steady-pace:L', \(day3 + 30_000), 1, 'learning', 'relearning', 1.25, 0.5, 8000, 'typed', 'session',
           'SENTINEL_ANSWER_7f3a', 0);
        INSERT INTO intrusion_log (id, ts, surface, "trigger", decision, reason, outcome, durationMs, mode, micHolders,
                                   audioOutHolders, assertionHolders, frontmostBundleId, refundedCost) VALUES
          (1, \(day1 + 3_600_000), 'overlay', 'idleReturn', 'defer', 'camera in use', 'deferred', NULL, NULL,
           '["SENTINEL_HOLDER_6b6b"]', NULL, 'SENTINEL_HOLDER_6b6b', 'SENTINEL_BUNDLE_7c7c', NULL),
          (2, \(day2 + 3_600_000), 'gate', 'unlock', 'allow', 'paused until 9:41 PM SENTINEL_REASON_5b2e', 'completed', 48000, 'poster',
           NULL, NULL, NULL, 'SENTINEL_BUNDLE_7c7c', 0);
        INSERT INTO exam_attempt (id, kind, blueprintId, seed, startedAt, endedAt, status, integrity, integrityJSON, pausedMs, excluded) VALUES
          ('\(attemptId)', 'placement', 'placement-v1', 7, \(day2 + 7_200_000), \(day2 + 8_700_000), 'done', 'CLEAN',
           '{"detail":"SENTINEL_TIVRA_6c1f"}', 0, '["SENTINEL_ITEM_5d5d"]');
        INSERT INTO exam_response (attemptId, itemId, sectionId, skill, answer, correct, latencyMs, scoreRaw, scoreMax, scoreSource) VALUES
          ('\(attemptId)', 'r-1', 'reading', 'reading', '{"text":"SENTINEL_EXAM_ANSWER_93ab"}', 0, 30000, 2.0, 3.0, 'objective'),
          ('\(attemptId)', 'r-2', 'reading', 'reading', '{"choice":1}', 1, 12000, 1.0, 1.0, 'objective'),
          ('\(attemptId)', 'g-1', 'grammar', 'grammar', '{"choice":0}', 0, 9000, 5.0, 6.0, 'objective'),
          ('\(attemptId)', 's-1', 'interview', 'speaking', '{"text":"SENTINEL_EXAM_ANSWER_93ab"}', 0, 45000, 4.0, 5.0, 'wer'),
          ('\(attemptId)', 'w-1', 'email', 'writing', '{"text":"SENTINEL_EXAM_ANSWER_93ab"}', NULL, 600000, NULL, 5.0, 'claude');
        INSERT INTO exam_progress (attemptId, sectionIndex, pausedBetweenSections, updatedAt, notes) VALUES
          ('\(attemptId)', 4, 0, \(day2 + 8_700_000), '{"w-1":"SENTINEL_PROGRESS_NOTE_77aa"}');
        INSERT INTO band_history (id, ts, day, attemptId, kind, skill, band, low, high, thetaMean, sd, verified) VALUES
          (1, \(day2 + 8_700_000), 20260106, '\(attemptId)', 'placement', 'reading', 4.0, 3.5, 4.5, 0.2, 0.5, 1),
          (2, \(day2 + 8_700_000), 20260106, '\(attemptId)', 'placement', 'grammar', 4.0, 3.5, 4.5, 0.1, 0.5, 1),
          (3, \(day2 + 8_700_000), 20260106, '\(attemptId)', 'placement', 'speaking', 3.5, 3.0, 4.0, -0.3, 0.6, 1),
          (4, \(day2 + 9_300_000), 20260106, '\(attemptId)', 'placement', 'writing', 3.0, 2.5, 3.5, -0.5, 0.7, 1),
          (5, \(day2 + 9_400_000), 20260106, '\(attemptId)', 'placement', 'writing', 3.5, 3.0, 4.0, -0.4, 0.6, 1),
          (6, \(day2 + 9_400_000), 20260106, '\(attemptId)', 'placement', 'overall', 4.0, 3.5, 4.5, 0.0, 0.4, 1),
          (7, \(day2 + 9_400_000), 20260106, '\(attemptId)', 'placement', 'public', 4.0, 3.5, 4.5, 0.0, 0.4, 1);
        INSERT INTO writing_entry (id, ts, surface, skill, promptId, prompt, text, wordCount, metrics, localGate, gradeStatus,
                                   gradeJSON, rubricVersion) VALUES
          (1, \(day3 + 3_600_000), 'gate', 'writing', 'life-007', 'SENTINEL_PROMPT_0e9d', 'SENTINEL_WRITING_5c8e', 31,
           '{"wordCount":31,"connectors":["SENTINEL_CONNECTOR_1f1f"]}', '{"words":31,"chunk":true}', 'graded',
           '{"score":3.25,"medians":{"task":3.0},"runs":[{"criteria":[{"name":"task","score":3,"evidence_quotes":["SENTINEL_QUOTE_2b6d"],"cefr":"B2"}],"errors":[{"span":"SENTINEL_SPAN_4a4a","category":"articles","correction":"SENTINEL_CORRECTION_8e8e","rule_short":"SENTINEL_RULE_9f9f"}],"feedback_line":"SENTINEL_FEEDBACK_6d6d"}]}',
           'v1');
        INSERT INTO claude_job (kind, payload, status, nextAttemptAt, createdAt, result, error) VALUES
          ('grade', '{"prompt":"SENTINEL_CLAUDE_PROMPT_3c3c"}', 'done', \(day3), \(day3), '{"text":"SENTINEL_CLAUDE_RESULT_5e5e"}',
           'SENTINEL_CLAUDE_ERROR_7a7a');
        INSERT INTO grade_run (ts, targetKind, targetId, criterion, score, evidence, model, runIndex, rubricVersion, calibrationVersion) VALUES
          (\(day3), 'writing_entry', 1, 'task', 3.0, '["SENTINEL_QUOTE_2b6d"]', 'sonnet', 0, 'v1', 'c1');
        INSERT INTO error_ledger (category, example, correction, firstSeen, lastSeen) VALUES
          ('articles', 'SENTINEL_LEDGER_EXAMPLE_1c1c', 'SENTINEL_LEDGER_CORRECTION_2d2d', \(day3), \(day3));
        INSERT INTO integrity_event (attemptId, ts, kind, detail, durationMs) VALUES
          ('\(attemptId)', \(day2 + 7_500_000), 'tivra', 'SENTINEL_TIVRA_DETAIL_4b4b', 2000);
        INSERT INTO practice_session (mode, kind, startedAt, endedAt, turns, learnerWords, detail) VALUES
          ('conversation', 'standup', \(day3), \(day3 + 300_000), 4, 40, '{"transcript":"SENTINEL_TRANSCRIPT_8c8c"}');
        INSERT INTO reading_log (ts, day, itemId, minutes, note) VALUES (\(day3), 20260107, 'book-1', 15, 'SENTINEL_READING_NOTE_6e6e');
        INSERT INTO if_then_plan (cue, action, createdAt) VALUES ('SENTINEL_PLAN_CUE_0a0a', 'SENTINEL_PLAN_ACTION_0b0b', \(day1));
        INSERT INTO weekly_review (weekStart, createdAt, answers, hatchCounts) VALUES
          (20260104, \(day1), '{"worked":"SENTINEL_WEEKLY_ANSWER_0d0d"}', '{}');
        INSERT INTO quest (id, day, slot, template, title, metric, target, rewardXP, rewardScales) VALUES
          ('20260108-core', 20260108, 'core', 'clearDue', 'SENTINEL_QUEST_TITLE_0f0f', 'reviews', 10, 50, 5);
        INSERT INTO library_item (itemId, status, startedAt, updatedAt, abandonReason) VALUES
          ('book-1', 'abandoned', \(day1), \(day3), 'SENTINEL_ABANDON_REASON_1e1e');
        INSERT INTO penalty_rule (kind, enabled, params, createdAt, effectiveAt, direction) VALUES
          ('responseCost', 1, '{"note":"SENTINEL_RULE_PARAMS_2f2f"}', \(day1), \(day1), 'tighten');
        INSERT INTO app_meta (key, value) VALUES ('fixture.note', 'SENTINEL_META_4c4c');
        INSERT INTO mascot_state (id, stage, stageSince, vitality, spirit, cosmetics, installedDay, lastSettledDay) VALUES
          (1, 3, \(day1), 72, 40, '{"owned":[],"equipped":[]}', 20260101, 20260107);
        INSERT INTO scales_event (ts, amount, source, refId) VALUES
          (\(day1), 30, 'xp', NULL), (\(day2), 15, 'quest', '20260106-core'), (\(nowMs - 10_800_000), -20, 'penalty.missedMinimum', '20260107');
        INSERT INTO day_stat (day, penaltyEvents) VALUES (20260107, 1), (20260108, 3);
        INSERT INTO penalty_event (id, ruleId, ts, day, cost, vitality, scales, task, outcome, refunded) VALUES
          (1, 'responseCost', \(nowMs - 10_800_000), 20260108, 'missedMinimum', -10, -20, NULL, 'fired', 0),
          (2, 'responseCost', \(nowMs - 7_200_000), 20260108, 'overlaySkip', -3, 0, NULL, 'escaped', 1),
          (3, 'extraCards', \(nowMs - 3_600_000), 20260108, 'none', 0, 0, 'SENTINEL_TASK_3a3a', 'fired', 0);
        """
        try db.execute(sql: sql)
    }
}
