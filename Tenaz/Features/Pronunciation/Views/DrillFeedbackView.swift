import SwiftUI
import TenazCore

/// A step's feedback in big type: a verdict word with its glyph, then the detail.
struct DrillFeedbackView: View {
    let step: DrillStep
    let feedback: DrillFeedback

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            Label(verdict, systemImage: glyph)
                .font(Typography.displayM)
                .foregroundStyle(Tokens.ink)
            detail
        }
    }

    private var glyph: String {
        switch feedback.good {
        case true?: "checkmark.circle.fill"
        case false?: "arrow.uturn.backward.circle.fill"
        case nil: "ear"
        }
    }

    private var verdict: String {
        switch feedback {
        case let .words(r, _, typed):
            typed ? "\(percent(r.score)) of the words (typed)" : "\(percent(r.score)) clear"
        case let .choice(correct, played, _): correct ? "Right: \(played)" : "It was \(played)"
        case let .pair(v, _):
            switch v {
            case .intended: "Clear!"
            case .heardPair: "That sounded like the other word"
            case .unclear: "I didn't catch it"
            }
        case let .stressChoice(correct, _): correct ? "Right" : "Not that one"
        case let .stressSaid(recognised, _): recognised ? "Recognised" : "Not recognised"
        case let .tune(c, _, _, _, _):
            switch c {
            case nil: "No pitch to measure"
            case let c?: c.learnerEnding == c.modelEnding ? "Same tune: \(c.modelEnding.rawValue)" : "Yours: \(c.learnerEnding.rawValue), Tena: \(c.modelEnding.rawValue)"
            }
        case .nothingHeard: "Nothing heard. Try again"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch feedback {
        case let .words(r, wpm, typed):
            AlignedWordsView(result: r, font: step.isReadAloud ? Typography.display(24, weight: 700) : Typography.display(34, weight: 800))
            if let wpm, !typed {
                line("\(Int(wpm.rounded())) words a minute · \(PronunciationJudge.pace(wpm))")
            }
            if typed { line("No microphone, so this checked your listening, not your pronunciation.") }
            if r.confidencesMissing { line("The recogniser gave no confidence this time, so unclear words aren't marked.") }
        case let .choice(_, played, picked):
            if case let .pairListen(set, _, _) = step {
                line(played == picked ? set.tip : "You picked \"\(picked)\". \(set.tip)")
            }
        case let .pair(v, heard):
            if case let .pairSay(set, pair, first) = step {
                line(v == .unclear ? "Heard \"\(heard)\". Say just the word, a little louder." :
                    v == .heardPair ? "Heard \"\(heard)\", not \"\(pair.word(first))\". \(set.tip)" : "Heard \"\(heard)\".")
            }
        case let .stressChoice(_, picked):
            if case let .stressChoose(w) = step {
                StressedWord(word: w).font(Typography.display(80))
                line(picked == w.stress ? w.note : "You picked \"\(w.syllables[picked])\". \(w.note)")
            }
        case let .stressSaid(recognised, peak):
            if case let .stressSay(w) = step {
                StressedWord(word: w).font(Typography.display(80))
                if let peak {
                    line(peak == w.stress ? "Your voice peaked on \(w.syllables[peak].uppercased()), as it should (rough check)."
                        : "Your voice peaked on \"\(w.syllables[peak])\"; aim for \(w.syllables[w.stress].uppercased()) (rough check: pitch only).")
                } else if recognised {
                    line("I couldn't measure the pitch, only that the word came through.")
                }
            }
        case let .tune(c, learner, model, source, heard):
            ContourChart(model: model, learner: learner, modelName: source == .recording ? "Tena" : "the usual tune")
            if let c {
                line("Tune match \(percent(c.score)). A rough guide from pitch alone; your words: \"\(heard)\".")
            } else {
                line("Your voice's pitch couldn't be measured this time. Try again a little louder.")
            }
        case .nothingHeard:
            line("Speak right after pressing Say it. Typing is fine too where it's offered.")
        }
    }

    private func line(_ s: String) -> some View {
        Text(s).font(Typography.body).foregroundStyle(Tokens.ink.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}

extension DrillStep {
    var isReadAloud: Bool { if case .readAloud = self { true } else { false } }
}
