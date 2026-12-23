import SwiftUI
import TenazCore

/// The poster's bonus slot: the instruction, the prompt, then the options (or the chunks to order)
/// and the verdict. Same flood, top bar and escape footer as a card slot.
struct OverlayBonusPrompt: View {
    @Bindable var model: OverlayModel
    let bonus: BonusExercise

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Text(bonus.instruction)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Tokens.brand)
            switch bonus.kind {
            case .grammar:
                OverlayGapSentence(sentence: bonus.text)
            case .order:
                hero("\u{201C}\(bonus.text)\u{201D}")
            case .fix:
                hero(bonus.text)
            case .listen:
                hero("What is the best reply?")
                Button { model.play() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.wave.2.fill")
                        Text("Play the line")
                        KeyCap("⌘P")
                    }
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.ink)
                .padding(.leading, -Tokens.Space.s)
                .keyboardShortcut("p", modifiers: .command)
                .disabled(model.phase != .asking)
            }
        }
    }

    private func hero(_ text: String) -> some View {
        Text(text)
            .font(Typography.display(56, weight: 800))
            .foregroundStyle(Tokens.ink)
            .lineLimit(3)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct OverlayBonusAnswer: View {
    @Bindable var model: OverlayModel
    let bonus: BonusExercise

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            if bonus.kind == .order {
                if model.phase == .asking { order }
            } else {
                OverlayChoiceGrid(options: bonus.options, picked: picked, correct: picked == nil ? nil : bonus.correctOption) { model.choose($0) }
            }
            OverlayVerdict(phase: model.phase, next: { model.submit() }, bonus: true,
                           givenLabel: bonus.kind == .order ? "You built" : "You picked")
        }
    }

    private var built: String { model.placed.map { bonus.chunks[$0] }.joined(separator: " ") }

    @ViewBuilder private var order: some View {
        Text(built.isEmpty ? "Tap the words in order" : built)
            .font(.system(size: 26, weight: .medium, design: .rounded))
            .foregroundStyle(built.isEmpty ? Tokens.brand : Tokens.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, Tokens.Space.l)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(Tokens.paper))
        WordFlow(spacing: Tokens.Space.m, lineSpacing: Tokens.Space.xs) {
            ForEach(bonus.chunks.indices, id: \.self) { i in
                let used = model.placed.contains(i)
                Button { model.place(i) } label: {
                    HStack(spacing: 6) {
                        KeyCap("\(i + 1)")
                        Text(bonus.chunks[i]).font(.system(size: 22, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Tokens.ink)
                }
                .buttonStyle(.ink)
                .opacity(used ? 0.25 : 1)
                .disabled(used)
                .keyboardShortcut(KeyEquivalent(Character(String(min(i + 1, 9)))), modifiers: [])
                .accessibilityLabel("Chunk \(i + 1): \(bonus.chunks[i])")
            }
        }
        HStack(spacing: Tokens.Space.m) {
            Button { model.unplace() } label: {
                HStack(spacing: 6) {
                    Text("Undo")
                    KeyCap("⌫")
                }
            }
            .buttonStyle(.ink)
            .keyboardShortcut(.delete, modifiers: [])
            .disabled(model.placed.isEmpty)
            Spacer(minLength: 0)
            Button { model.submit() } label: {
                HStack(spacing: Tokens.Space.s) {
                    Text("Check").fixedSize()
                    KeyCap("Return")
                }
            }
            .buttonStyle(.fat)
            .keyboardShortcut(.defaultAction)
            .disabled(model.placed.count < bonus.chunks.count)
            .frame(width: 210)
        }
    }

    /// The option they chose, once answered.
    private var picked: Int? {
        switch model.phase {
        case .correct: bonus.correctOption
        case let .wrong(_, given, _): bonus.options.firstIndex(of: given)
        default: nil
        }
    }
}
