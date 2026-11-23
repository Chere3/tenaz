import TenazCore

/// The steps of one session for each drill. Sized so a finished session clears the credit floor
/// (`PracticeCredit.pronunciationAttempts`) with room for a few "try again"s.
enum DrillPlan {
    static func steps<G: RandomNumberGenerator>(_ drill: PronunciationDrill, content: PronunciationContent,
                                                 lines: [ExamItem], pairSet: String?, using rng: inout G) -> [DrillStep] {
        switch drill {
        case .shadowing:
            let pool = lines.filter { [.b1, .b1Plus, .b2].contains($0.level) && $0.sentence != nil }
            return pool.shuffled(using: &rng).prefix(8).compactMap { item in
                item.sentence.map { DrillStep.shadow(text: $0, voice: item.voice) }
            }
        case .minimalPairs:
            guard let set = content.pairSets.first(where: { $0.id == pairSet }) ?? content.pairSets.first else { return [] }
            let pairs = set.pairs.shuffled(using: &rng)
            let listen = pairs.prefix(6).map { DrillStep.pairListen(set: set, pair: $0, first: Bool.random(using: &rng)) }
            let say = pairs.filter(\.sayable).suffix(6).map { DrillStep.pairSay(set: set, pair: $0, first: Bool.random(using: &rng)) }
            return Array(listen) + Array(say)
        case .readAloud:
            return content.passages.shuffled(using: &rng).prefix(2).map(DrillStep.readAloud)
        case .stressIntonation:
            let words = content.stress.shuffled(using: &rng).prefix(5)
            let stress = words.flatMap { [DrillStep.stressChoose($0), .stressSay($0)] }
            let rises = content.intonation.filter { $0.tune == .rise }.shuffled(using: &rng).prefix(2)
            let falls = content.intonation.filter { $0.tune == .fall }.shuffled(using: &rng).prefix(2)
            let tunes = (Array(rises) + Array(falls)).shuffled(using: &rng).map(DrillStep.intonation)
            return stress + tunes
        }
    }
}
