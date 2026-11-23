import Foundation
import TenazCore

extension SelfTest {
    /// `--tenaz-selftest voice`: starts the live Kokoro helper from this build and synthesises two
    /// sentences to its cache, printing cold start and per-sentence latency. Plays nothing; a helper
    /// that cannot start is reported (Tena would use the system voice) and is not a failure.
    static func voice(environment env: AppEnvironment) async -> Int32 {
        let helper = KokoroHelper(paths: env.paths)
        let clock = ContinuousClock()
        let began = clock.now
        helper.start()
        while helper.state == .starting, clock.now - began < KokoroHelper.startLimit {
            try? await Task.sleep(for: .milliseconds(50))
        }
        print("helper: \(helper.state) after \(String(format: "%.2f", (clock.now - began).seconds)) s")
        guard helper.state == .ready else { return 0 }
        var failed = false
        let stamp = Int(Date().timeIntervalSince1970)
        for text in ["Thanks for joining, everyone.", "So, what would you say is the main risk this quarter? (\(stamp))"] {
            let t = clock.now
            let url = await helper.synthesize(text, voice: TenaVoice.tena, deadline: .seconds(10))
            print("  \(text.count) chars → \(url?.lastPathComponent ?? "nil") in \(String(format: "%.2f", (clock.now - t).seconds)) s")
            failed = failed || url == nil
        }
        helper.shutdown()
        return failed ? 1 : 0
    }

    /// `--tenaz-selftest practice`: a scripted conversation session through the shared pieces on an
    /// in-memory database (no microphone, no audio): transcriber → store → gamification.
    static func practice() async -> Int32 {
        do {
            let db = try TenazDatabase.inMemory()
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("Content") else { return 1 }
            let engine = try GamificationEngine.bundled(database: db, contentRoot: root)
            let stt = ScriptedTranscriber(script: (1...4).map {
                SpokenUtterance(text: "In turn \($0) I explained the dashboard numbers to the supply team clearly.", ending: .silence)
            })
            var turns = 0, words = 0
            while let u = await stt.listen(.conversation) { turns += 1; words += u.wordCount }
            let session = PracticeSessionRecord(mode: .conversation, kind: ConversationScenario.meeting.rawValue,
                                                startedAt: Date(), endedAt: Date(), turns: turns, learnerWords: words, score: 0.7)
            let (saved, effects) = try PracticeStore(database: db).finish(session, engine: engine)
            print("practice: \(turns) turns \(words) words xp \(saved.xp) production \(effects != nil)")
            return saved.xp > 0 ? 0 : 1
        } catch {
            print("practice: \(error)")
            return 1
        }
    }
}
