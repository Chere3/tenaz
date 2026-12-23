import Foundation
import TenazCore

/// Fixed review screens for snapshots, built from real bundled entries.
extension ReviewViewState {
    static let sampleProgress = ReviewProgress(answered: 6, correct: 5, remaining: 8, xp: 64, combo: 4, correctToday: 5)

    static let clozeCard = ReviewCardModel(
        id: "workplace-meetings-follow-up:C", type: .cloze, text: "I will ____ with the vendor about the missing invoice tomorrow.",
        hint: "dar seguimiento, retomar", expected: "follow up", headword: "follow up",
        exampleEn: "I will follow up with the vendor about the missing invoice tomorrow.",
        exampleEs: "Le daré seguimiento al proveedor sobre la factura faltante mañana.", gloss: "dar seguimiento, retomar"
    )

    static let recognitionCard = ReviewCardModel(
        id: "false-friends-eventually:R", type: .recognition, text: "eventually", hint: "The build failed twice, but it eventually passed.",
        options: ["eventualmente, a veces", "al final, con el tiempo", "en realidad, de hecho", "suponer, dar por hecho"], correctOption: 1,
        expected: nil, headword: "eventually", exampleEn: "The build failed twice, but it eventually passed.",
        exampleEs: "La compilación falló dos veces, pero al final pasó.", gloss: "al final, con el tiempo"
    )

    static let recallCard = ReviewCardModel(
        id: "b2-academic-assume:L", type: .recall, text: "suponer, dar por hecho", hint: "to think that something is true without having proof",
        expected: "assume", headword: "assume", exampleEn: "Don't assume that the client has read the report.",
        exampleEs: "No des por hecho que el cliente ha leído el informe.", gloss: "suponer, dar por hecho"
    )

    static let question = ReviewViewState(phase: .question(clozeCard), progress: sampleProgress)

    static let correct = ReviewViewState(
        phase: .feedback(recognitionCard, ReviewFeedback(correct: true, chosenOption: 1, xp: 12, backIn: 600, combo: 5)),
        progress: ReviewProgress(answered: 7, correct: 6, remaining: 7, xp: 76, combo: 5, correctToday: 6)
    )

    static let wrong = ReviewViewState(
        phase: .feedback(recallCard, ReviewFeedback(correct: false, typed: "asume", xp: 0, backIn: 60, combo: 0)),
        progress: ReviewProgress(answered: 8, correct: 6, remaining: 7, xp: 76, combo: 0, correctToday: 6)
    )

    static let phraseCard = ReviewCardModel(
        id: "meeting-phrases-paste-it-in-the-chat:L", type: .recall, text: "pegarlo en el chat", hint: "to put a link or text into the meeting chat",
        expected: "paste it in the chat", headword: "paste it in the chat", exampleEn: "Could you paste the link in the chat?",
        exampleEs: "¿Podrías pegar el enlace en el chat?", gloss: "pegarlo en el chat"
    )

    static let almost = ReviewViewState(
        phase: .feedback(phraseCard, ReviewFeedback(correct: true, missingWord: "it", typed: "paste in the chat", xp: 8, backIn: 330, combo: 2)),
        progress: ReviewProgress(answered: 7, correct: 6, remaining: 7, xp: 76, combo: 2, correctToday: 6)
    )

    static let stopped = ReviewViewState(
        phase: .feedback(recallCard, ReviewFeedback(correct: false, stopped: true, typed: "asume", xp: 0, combo: 0)),
        progress: ReviewProgress(answered: 8, correct: 6, remaining: 6, xp: 76, combo: 0, correctToday: 6)
    )

    static let eased = ReviewViewState(phase: .question(ReviewCardModel(
        id: "error-pattern-have-started:C", type: .cloze, text: "Since I joined the new team, I ____ having meetings in English.",
        hint: "he empezado a", options: ["started", "start", "have started", "am start"], correctOption: 2, expected: "have started",
        headword: "have started (a recent change)", exampleEn: "Since I joined the new team, I have started having meetings in English.",
        exampleEs: "Desde que entré al nuevo equipo, he empezado a tener reuniones en inglés.", gloss: "he empezado a"
    )), progress: sampleProgress)

    static let waiting = ReviewViewState(phase: .waiting(until: SnapshotFixtures.morning.addingTimeInterval(42)),
                                         progress: ReviewProgress(answered: 10, correct: 8, remaining: 2, xp: 98, combo: 2, correctToday: 8))

    static let checkpoint = ReviewViewState(phase: .checkpoint,
                                            progress: ReviewProgress(answered: 11, correct: 10, remaining: 6, xp: 120, combo: 3, correctToday: 10),
                                            mood: .proud)

    static let done = ReviewViewState(phase: .done(ReviewSummary(
        answered: 14, correct: 12, xp: 156, bestCombo: 8, correctToday: 12, productionsToday: 0, dayQualified: false,
        leveledUp: true, level: 4, mood: .ecstatic, stage: .juvenile, comingBack: 2
    )))
}

/// Bonus exercises for snapshots, copied from bundled items (and one sample mistake).
extension BonusExercise {
    static let sampleGrammar = BonusExercise(
        id: "grammar-a-004", kind: .grammar, text: "I want ____ join the call at ten.", options: ["that you", "you to", "you", "you will"],
        correctOption: 1, explanation: "After 'want' we use an object plus 'to' plus the verb.")

    static let sampleOrder = BonusExercise(
        id: "build-sentence-01", kind: .order, text: "Are you free tomorrow afternoon?", chunks: ["o'clock.", "I think", "three", "I'm free", "after"],
        answers: ["I think I'm free after three o'clock."])

    static let sampleFix = BonusExercise(
        id: "ledger:1", kind: .fix, text: "Which one is right?", detail: "depend on, not depend of",
        options: ["It depends of the budget.", "It depends on the budget."], correctOption: 1, explanation: "depend on, not depend of")

    static let sampleListen = BonusExercise(
        id: "lr-taskmaster-tm1s-0355fc60-t19", kind: .listen, text: "Is this for pickup or delivery?", detail: "female",
        options: ["The pizza was delicious, thank you very much.", "I paid with a credit card last time.",
                  "Please send it to my office at noon.", "I will pick it up."],
        correctOption: 3, explanation: "Pickup means you collect it yourself.")
}

extension ReviewViewState {
    static let bonusGrammar = ReviewViewState(phase: .bonus(.sampleGrammar, placed: []), progress: sampleProgress)
    static let bonusOrder = ReviewViewState(phase: .bonus(.sampleOrder, placed: [1, 3]), progress: sampleProgress)
    static let bonusFix = ReviewViewState(phase: .bonus(.sampleFix, placed: []), progress: sampleProgress)
    static let bonusListen = ReviewViewState(phase: .bonus(.sampleListen, placed: []), progress: sampleProgress)
    static let bonusRight = ReviewViewState(phase: .bonusFeedback(.sampleGrammar, BonusResult(correct: true, chosen: 1)), progress: sampleProgress)
    static let bonusWrong = ReviewViewState(
        phase: .bonusFeedback(.sampleOrder, BonusResult(correct: false, built: ["I'm free", "I think", "after", "three", "o'clock."])),
        progress: sampleProgress)
}
