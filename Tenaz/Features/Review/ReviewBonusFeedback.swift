import SwiftUI
import TenazCore

/// After a bonus answer the field turns like a card's: `.good` or `.fix`, the right answer big, the
/// learner's try struck through, the explanation. No XP and no "again in": a bonus is not a card.
struct ReviewBonusFeedback: View {
    let bonus: BonusExercise
    let result: BonusResult
    let next: () -> Void

    /// A one-word grammar answer is the hero; sentences are set smaller.
    private var heroSize: CGFloat {
        switch bonus.answerText.count {
        case ...12: 120
        case ...24: 72
        case ...48: 52
        default: 40
        }
    }

    private var mistake: String? {
        guard !result.correct else { return nil }
        if let chosen = result.chosen, bonus.options.indices.contains(chosen) { return bonus.options[chosen] }
        return result.built.isEmpty ? nil : result.built.joined(separator: " ")
    }

    /// The context the answer belongs in: the full sentence, the line it answers, what was heard.
    private var context: String? {
        switch bonus.kind {
        case .grammar: bonus.text.replacingOccurrences(of: "____", with: bonus.answerText)
        case .order: "Reply to \u{201C}\(bonus.text)\u{201D}"
        case .listen: "You heard \u{201C}\(bonus.text)\u{201D}"
        case .fix: nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let column = proxy.size.width * BleedTena.columnShare
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                if result.correct {
                    Sparkle(size: 22)
                        .padding(.leading, -Tokens.Space.l)
                        .padding(.bottom, Tokens.Space.xs)
                }
                Label(result.correct ? "Right!" : "Not quite", systemImage: result.correct ? "checkmark" : "arrow.uturn.backward")
                    .font(Typography.title)
                    .foregroundStyle(Tokens.ink)
                Text(bonus.answerText)
                    .font(Typography.display(heroSize))
                    .foregroundStyle(Tokens.ink)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -Tokens.Space.xs)
                VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    if let mistake {
                        Text("you \(bonus.kind == .order ? "built" : "picked") \(Text(mistake).strikethrough())")
                            .font(Typography.body)
                            .foregroundStyle(Tokens.brand)
                    }
                    if let context, context != bonus.answerText {
                        Text(context)
                            .font(Typography.body)
                            .foregroundStyle(Tokens.ink)
                    }
                    if let explanation = bonus.explanation, !explanation.isEmpty {
                        Text(explanation)
                            .font(Typography.body)
                            .foregroundStyle(Tokens.brand)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Tokens.Space.s)
                Button(action: next) {
                    HStack(spacing: Tokens.Space.s) {
                        Text(result.correct ? "Next" : "Got it")
                        KeyCap("Return")
                    }
                }
                .buttonStyle(.fat)
                .keyboardShortcut(.defaultAction)
                .frame(width: 200)
                .padding(.top, Tokens.Space.xl)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, column)
        }
        .accessibilityElement(children: .contain)
    }
}
