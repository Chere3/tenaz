import SwiftUI

/// Feedback after Return (tier S reward / penalty, under 100 ms). Wrong never shames: it shows the
/// right answer big, their try struck through, and when the word comes back. Ink on the flood, always.
struct OverlayVerdict: View {
    let phase: OverlayPhase
    var compact = false
    /// The pill's action in the poster (the same advance Return performs).
    var next: (() -> Void)?
    /// A bonus exercise: no XP, no "back in", and sentences rather than one word.
    var bonus = false
    var givenLabel = "You wrote"

    var body: some View {
        switch phase {
        case let .correct(xp, fix):
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                HStack(spacing: Tokens.Space.s) {
                    Label(bonus ? "Right" : (fix == nil ? "Remembered" : "Almost"), systemImage: "checkmark.circle.fill")
                        .font(compact ? Typography.display(18) : Typography.displayM)
                        .foregroundStyle(Tokens.ink)
                    if !bonus || xp > 0 {
                        Text("+\(xp) XP")
                            .font(Typography.numeric(compact ? 14 : 22))
                            .foregroundStyle(Tokens.ink)
                    }
                }
                if let fix {
                    Text(fix)
                        .font(.system(size: compact ? 13 : 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(Tokens.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
            }
        case let .wrong(expected, given, back):
            VStack(alignment: .leading, spacing: compact ? 2 : Tokens.Space.xs) {
                HStack(spacing: Tokens.Space.s) {
                    Text(givenLabel)
                        .font(.system(size: compact ? 12 : 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(Tokens.brand)
                    Text(given)
                        .font(.system(size: compact ? 12 : 22, weight: .medium, design: .rounded))
                        .strikethrough(true, color: Tokens.ink)
                        .foregroundStyle(Tokens.ink.opacity(0.6))
                        .lineLimit(1)
                }
                Text(expected)
                    .font(Typography.display(compact ? 36 : (bonus ? (expected.count > 24 ? 52 : 96) : 180)))
                    .foregroundStyle(Tokens.ink)
                    .lineLimit(bonus ? 2 : 1)
                    .minimumScaleFactor(0.3)
                if !bonus {
                    Label(back, systemImage: "arrow.uturn.backward")
                        .font(.system(size: compact ? 12 : 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(Tokens.ink)
                }
                if !compact, let next {
                    Button(action: next) {
                        HStack(spacing: Tokens.Space.s) {
                            Text("Next")
                            KeyCap("Return")
                        }
                    }
                    .buttonStyle(.fat)
                    .frame(width: 180)
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, Tokens.Space.s)
                }
            }
        default:
            EmptyView()
        }
    }
}
