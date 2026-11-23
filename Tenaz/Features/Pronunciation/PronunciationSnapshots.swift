import SwiftUI
import TenazCore

/// Pronunciation's snapshots (merged into SnapshotRegistry; add entries here, not there).
enum PronunciationSnapshots {
    static func screens(_ env: AppEnvironment) -> [String: SnapshotEntry] {
        let c = PronunciationRoot.bundledContent
        let size = CGSize(width: 980, height: 760)
        func entry(_ m: PronunciationModel) -> SnapshotEntry {
            SnapshotEntry(view: AnyView(PronunciationScreen(model: m, close: {})), size: size)
        }
        let line = "I apologize for the delay in sending the agenda."
        let heard = ["I", "apologize", "for", "delay", "in", "sending", "the", "gender"].enumerated().map {
            SpokenWord(text: $1, confidence: $0 == 1 ? 0.3 : 0.9, start: Double($0) * 0.38, duration: 0.3)
        }
        let shadowResult = DrillFeedback.words(WordAlignment.align(target: line, heard: heard), wpm: 132, typed: false)
        let ih = c.pairSets.first { $0.id == "ih-ee" }
        let pair = ih?.pairs.first ?? MinimalPair(a: "ship", b: "sheep")
        let set = ih ?? MinimalPairSet(id: "ih-ee", title: "ship / sheep", sounds: "/ɪ/ – /iː/", tip: "", pairs: [pair])
        let passage = c.passages.first ?? ReadAloudPassage(id: "x", cefr: "B2", title: "Sample", text: line)
        let readHeard = WordAlignment.tokens(passage.text).enumerated().compactMap { i, w -> SpokenWord? in
            i == 9 ? nil : SpokenWord(text: i == 20 ? "dater" : w, confidence: i % 13 == 4 ? 0.35 : 0.92, start: Double(i) * 0.4, duration: 0.3)
        }
        let word = c.stress.first { $0.word == "photography" } ?? StressWord(word: "present", syllables: ["pre", "sent"], stress: 0,
                                                                             carrier: "a present", note: "")
        let tune = c.intonation.first { $0.tune == .rise } ?? IntonationLine(id: "x", text: "Are you ready?", tune: .rise, note: "")
        let model = PitchTracker.template(.rise)
        let learner = PitchTracker.template(.fall).enumerated().map { $1 * 0.7 + sin(Double($0) / 2) * 0.4 }
        let tuneResult = DrillFeedback.tune(PitchTracker.compare(learner: learner, model: model), learner: learner, model: model,
                                            modelSource: .recording, heard: tune.text)
        let steps = [DrillStep.shadow(text: line, voice: "male")] + Array(repeating: DrillStep.shadow(text: line, voice: nil), count: 7)
        return [
            "pronunciation-shadowing": entry(.init(preview: .shadowing, content: c, steps: steps, index: 2, phase: .ready)),
            "pronunciation-shadowing-result": entry(.init(preview: .shadowing, content: c, steps: steps, index: 2, phase: .result(shadowResult))),
            "pronunciation-shadowing-nomic": entry(.init(preview: .shadowing, content: c, steps: steps, index: 0, phase: .ready,
                                                         micStatus: .notAsked)),
            "pronunciation-pairs": entry(.init(preview: .minimalPairs, content: c,
                                               steps: Array(repeating: .pairListen(set: set, pair: pair, first: false), count: 12),
                                               index: 3, phase: .ready)),
            "pronunciation-pairs-say": entry(.init(preview: .minimalPairs, content: c,
                                                   steps: Array(repeating: .pairSay(set: set, pair: pair, first: false), count: 12),
                                                   index: 7, phase: .ready)),
            "pronunciation-pairs-wrong": entry(.init(preview: .minimalPairs, content: c,
                                                     steps: Array(repeating: .pairSay(set: set, pair: pair, first: false), count: 12),
                                                     index: 7, phase: .result(.pair(.heardPair, heard: pair.a)))),
            "pronunciation-read": entry(.init(preview: .readAloud, content: c, steps: [.readAloud(passage), .readAloud(passage)],
                                              phase: .ready)),
            "pronunciation-read-result": entry(.init(preview: .readAloud, content: c, steps: [.readAloud(passage), .readAloud(passage)],
                                                     phase: .result(.words(WordAlignment.align(target: passage.text, heard: readHeard),
                                                                           wpm: 118, typed: false)))),
            "pronunciation-stress": entry(.init(preview: .stressIntonation, content: c,
                                                steps: Array(repeating: .stressChoose(word), count: 14), index: 4, phase: .ready)),
            "pronunciation-stress-said": entry(.init(preview: .stressIntonation, content: c,
                                                     steps: Array(repeating: .stressSay(word), count: 14), index: 5,
                                                     phase: .result(.stressSaid(recognised: true, peak: 0)))),
            "pronunciation-intonation": entry(.init(preview: .stressIntonation, content: c,
                                                    steps: Array(repeating: .intonation(tune), count: 14), index: 11,
                                                    phase: .result(tuneResult))),
            "pronunciation-done": entry(.init(preview: .minimalPairs, content: c, steps: [], phase: .done,
                                              summary: .init(score: 0.78, attempts: 12, spoken: 6, misses: ["sheep", "leave"], xp: 28,
                                                             wpm: nil))),
        ]
    }
}
