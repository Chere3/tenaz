import SwiftUI
import TenazCore

extension BonusExercise {
    /// The plain-words line above a bonus exercise.
    var instruction: String {
        switch kind {
        case .grammar: "Bonus: pick the word that fits"
        case .order: "Bonus: put the words in order"
        case .fix: "Bonus: one of your own mistakes"
        case .listen: "Bonus: listen, then pick the best reply"
        }
    }

    /// "Press 1, 2, 3 or 4" for the options shown.
    var keysHint: String {
        let keys = options.indices.map { "\($0 + 1)" }
        guard let last = keys.last else { return "" }
        return keys.count == 1 ? "Press \(last)" : "Press \(keys.dropLast().joined(separator: ", ")) or \(last)"
    }
}

/// A bonus exercise on the `.turn` flood, laid out like a card question: the instruction, the
/// prompt as the hero, the options (or the chunks to order), then "I don't know" and the primary.
struct ReviewBonusQuestion: View {
    let bonus: BonusExercise
    let placed: [Int]
    let actions: ReviewActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Tokens.Space.l)
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                Text(bonus.instruction)
                    .font(Typography.labelBold)
                    .foregroundStyle(Tokens.brand)
                hero
            }
            .frame(maxWidth: 820, alignment: .leading)
            Spacer(minLength: Tokens.Space.l)
                .frame(maxHeight: Tokens.Space.xxl)
            if bonus.kind == .order {
                BonusOrderBoard(bonus: bonus, placed: placed, place: actions.place)
            } else {
                ChoiceGrid(options: bonus.options, choose: actions.choose)
            }
            Spacer(minLength: Tokens.Space.l)
            bar
        }
    }

    @ViewBuilder private var hero: some View {
        switch bonus.kind {
        case .grammar:
            GapSentence(sentence: bonus.text, size: bonus.text.count > 90 ? 40 : 50)
        case .order:
            Text("\u{201C}\(bonus.text)\u{201D}")
                .font(Typography.prompt)
                .foregroundStyle(Tokens.ink)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
        case .fix:
            Text(bonus.text)
                .font(Typography.prompt)
                .foregroundStyle(Tokens.ink)
        case .listen:
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text("What is the best reply?")
                    .font(Typography.prompt)
                    .foregroundStyle(Tokens.ink)
                Button(action: actions.replay) {
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.wave.2.fill")
                        Text("Play again")
                        KeyCap("⌘R")
                    }
                }
                .buttonStyle(.ink)
                .padding(.leading, -Tokens.Space.s)
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }

    private var bar: some View {
        HStack(spacing: Tokens.Space.m) {
            Button(action: actions.reveal) {
                HStack(spacing: 6) {
                    Text("I don't know")
                    KeyCap("⌘D")
                }
            }
            .buttonStyle(.ink)
            .padding(.leading, -Tokens.Space.s)
            .keyboardShortcut("d", modifiers: .command)
            Spacer()
            if bonus.kind == .order {
                Button(action: actions.unplace) {
                    HStack(spacing: 6) {
                        Text("Undo")
                        KeyCap("⌫")
                    }
                }
                .buttonStyle(.ink)
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(placed.isEmpty)
                Button(action: actions.submit) {
                    HStack(spacing: Tokens.Space.s) {
                        Text("Check")
                        KeyCap("Return")
                    }
                }
                .buttonStyle(.fat)
                .keyboardShortcut(.defaultAction)
                .disabled(placed.count < bonus.chunks.count)
                .frame(width: 200)
            } else {
                Text(bonus.keysHint)
                    .font(Typography.label)
                    .foregroundStyle(Tokens.brand)
            }
        }
    }
}

/// The sentence being built (on the paper sheet, in the answer face) and the chunks still to place
/// as text buttons with their number keys.
struct BonusOrderBoard: View {
    let bonus: BonusExercise
    let placed: [Int]
    let place: (Int) -> Void

    private var built: String { placed.map { bonus.chunks[$0] }.joined(separator: " ") }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            Text(built.isEmpty ? "Tap the words in order" : built)
                .font(.system(size: 34, weight: .medium, design: .rounded))
                .foregroundStyle(built.isEmpty ? Tokens.brand : Tokens.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(Tokens.paper))
                .accessibilityLabel(built.isEmpty ? "Nothing placed yet" : "Your sentence: \(built)")
            WordFlow(spacing: Tokens.Space.l, lineSpacing: Tokens.Space.s) {
                ForEach(bonus.chunks.indices, id: \.self) { i in
                    let used = placed.contains(i)
                    Button { place(i) } label: {
                        HStack(spacing: 6) {
                            if i < 9 { KeyCap("\(i + 1)") }
                            Text(bonus.chunks[i])
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(Tokens.ink)
                    }
                    .buttonStyle(.ink)
                    .opacity(used ? 0.25 : 1)
                    .disabled(used)
                    .modifier(DigitShortcut(index: i))
                    .accessibilityLabel("Chunk \(i + 1): \(bonus.chunks[i])")
                }
            }
        }
    }
}

/// Keys 1-9 for the first nine chunks.
private struct DigitShortcut: ViewModifier {
    let index: Int

    func body(content: Content) -> some View {
        if index < 9 {
            content.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
        } else {
            content
        }
    }
}
