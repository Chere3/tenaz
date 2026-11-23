import Foundation
import GRDB
import TenazCore

extension SelfTest {
    /// `--tenaz-selftest pronunciation`: checks the bundled drill content, then runs a scripted
    /// minimal-pairs and a shadowing session through `PronunciationModel` on an in-memory database
    /// (no microphone, no audio): choices, scripted speech, scoring, one saved row each, ledger misses.
    @MainActor
    static func pronunciation(environment env: AppEnvironment) async -> Int32 {
        let content = PronunciationRoot.bundledContent
        let problems = content.problems()
        print("pronunciation content: \(content.pairSets.count) contrasts, \(content.pairSets.map(\.pairs.count).reduce(0, +)) pairs, "
            + "\(content.passages.count) passages, \(content.stress.count) stress words, \(content.intonation.count) tunes, "
            + "\(problems.count) problems")
        problems.forEach { print("  \($0)") }
        do {
            let db = try TenazDatabase.inMemory()
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("Content") else { return 1 }
            let engine = try GamificationEngine.bundled(database: db, contentRoot: root)
            let store = PronunciationStore(database: db)

            // Minimal pairs: right on every choice; says the intended word except once (the pair word).
            let stt = ScriptedTranscriber()
            let pairs = PronunciationModel(drill: .minimalPairs, content: content, lines: [], transcriber: stt, player: nil,
                                           recorder: nil, store: store, engine: engine)
            var wrongOnce = false
            stt.script = pairs.steps.compactMap { step in
                guard case let .pairSay(_, pair, first) = step else { return nil }
                let say = wrongOnce ? pair.word(first) : pair.word(!first)
                wrongOnce = true
                return SpokenUtterance(text: say, words: [SpokenWord(text: say, confidence: 0.9, start: 0, duration: 0.4)],
                                       ending: .silence)
            }
            var verdicts: [String] = []
            while let step = pairs.step {
                if case let .pairListen(_, _, first) = step { pairs.choose(first: first) } else { await pairs.listen() }
                if case let .result(f) = pairs.phase { verdicts.append(f.good.map { $0 ? "ok" : "miss" } ?? "?") }
                await pairs.next()
            }
            print("minimal pairs: \(verdicts.joined(separator: " ")) → score \(pairs.summary?.score ?? -1) xp \(pairs.summary?.xp ?? -1)")

            // Shadowing: repeats each line with its last word dropped.
            let stt2 = ScriptedTranscriber()
            let shadow = PronunciationModel(drill: .shadowing, content: content, lines: env.content.items(of: .listenRepeat),
                                            transcriber: stt2, player: nil, recorder: nil, store: store, engine: engine)
            stt2.script = shadow.steps.map { step in
                let said = WordAlignment.tokens(step.line).dropLast().joined(separator: " ")
                return SpokenUtterance(text: said, words: WordAlignment.tokens(said).map {
                    SpokenWord(text: $0, confidence: 0.9, start: 0, duration: 0.3)
                }, ending: .silence)
            }
            while shadow.step != nil {
                await shadow.listen()
                await shadow.next()
            }
            print("shadowing: \(shadow.steps.count) lines → score \(shadow.summary?.score ?? -1) xp \(shadow.summary?.xp ?? -1)")

            let (rows, ledger) = try await db.writer.read { db in
                (try Int.fetchOne(db, sql: "SELECT count(*) FROM practice_session WHERE mode = 'pronunciation'") ?? 0,
                 try Int.fetchOne(db, sql: "SELECT count(*) FROM error_ledger WHERE category = ?",
                                  arguments: [PronunciationStore.category]) ?? 0)
            }
            print("saved sessions \(rows), ledger rows \(ledger)")
            let ok = problems.isEmpty && rows == 2 && ledger >= 2 && verdicts.contains("miss")
                && (pairs.summary?.xp ?? 0) > 0 && (shadow.summary?.xp ?? 0) > 0
            return ok ? 0 : 1
        } catch {
            print("pronunciation: \(error)")
            return 1
        }
    }
}
