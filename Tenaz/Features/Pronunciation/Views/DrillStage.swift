import SwiftUI
import TenazCore

/// The middle of the drill screen: the current step's prompt, or its feedback.
struct DrillStage: View {
    let model: PronunciationModel

    var body: some View {
        if let step = model.step {
            VStack(alignment: .leading, spacing: Tokens.Space.l) {
                Text(instruction(step))
                    .font(Typography.title)
                    .foregroundStyle(Tokens.ink.opacity(0.75))
                if case let .result(feedback) = model.phase {
                    DrillFeedbackView(step: step, feedback: feedback)
                } else {
                    prompt(step)
                }
                if model.phase == .listening {
                    Label(model.partial.isEmpty ? "Listening…" : model.partial, systemImage: "waveform")
                        .font(Typography.body)
                        .foregroundStyle(Tokens.ink)
                        .lineLimit(2)
                } else if model.phase == .playing {
                    Label("Tena is speaking", systemImage: "speaker.wave.2")
                        .font(Typography.label)
                        .foregroundStyle(Tokens.ink.opacity(0.7))
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
        }
    }

    private func instruction(_ step: DrillStep) -> String {
        switch step {
        case .shadow: "Listen, then say it right after Tena."
        case let .pairListen(set, _, _): "Which word did Tena say? \(set.sounds)"
        case let .pairSay(set, _, _): "Say this word. \(set.sounds)"
        case .readAloud: "Read it aloud at your normal pace."
        case .stressChoose: "Which syllable is stressed?"
        case .stressSay: "Say the word on its own, with the stress."
        case let .intonation(line): line.tune == .rise ? "Say it with the voice going up at the end." : "Say it with the voice going down at the end."
        }
    }

    @ViewBuilder
    private func prompt(_ step: DrillStep) -> some View {
        switch step {
        case let .shadow(text, _):
            Text(text).font(Typography.prompt).foregroundStyle(Tokens.ink).fixedSize(horizontal: false, vertical: true)
        case let .pairListen(_, pair, _):
            HStack(spacing: Tokens.Space.l) {
                choice(pair.a, key: "1") { model.choose(first: true) }
                choice(pair.b, key: "2") { model.choose(first: false) }
            }
        case let .pairSay(set, pair, first):
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text(pair.word(first)).font(Typography.display(120)).foregroundStyle(Tokens.ink)
                    .minimumScaleFactor(0.5).lineLimit(1)
                Text("not \"\(pair.word(!first))\" · \(set.tip)")
                    .font(Typography.body).foregroundStyle(Tokens.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case let .readAloud(p):
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text(p.title).font(Typography.displayS).foregroundStyle(Tokens.ink)
                Text(p.text).font(Typography.display(26, weight: 600)).foregroundStyle(Tokens.ink)
                    .lineSpacing(6).fixedSize(horizontal: false, vertical: true)
            }
        case let .stressChoose(w):
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                HStack(spacing: Tokens.Space.s) {
                    ForEach(Array(w.syllables.enumerated()), id: \.offset) { i, s in
                        choice(s, key: "\(i + 1)") { model.chooseSyllable(i) }
                    }
                }
                Text(w.carrier).font(Typography.body).foregroundStyle(Tokens.ink.opacity(0.75))
            }
        case let .stressSay(w):
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                StressedWord(word: w).font(Typography.display(96))
                Text(w.carrier).font(Typography.body).foregroundStyle(Tokens.ink.opacity(0.75))
            }
        case let .intonation(line):
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.m) {
                    Text(line.text).font(Typography.prompt).foregroundStyle(Tokens.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: line.tune == .rise ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Tokens.ink)
                        .accessibilityLabel(line.tune == .rise ? "rising" : "falling")
                }
                Text(line.note).font(Typography.body).foregroundStyle(Tokens.ink.opacity(0.75))
            }
        }
    }

    private func choice(_ title: String, key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Tokens.Space.xs) {
                Text(title).font(Typography.display(56)).lineLimit(1).minimumScaleFactor(0.5)
                KeyCap(key)
            }
            .foregroundStyle(Tokens.ink)
            .padding(.horizontal, Tokens.Space.l)
            .padding(.vertical, Tokens.Space.m)
            .frame(minWidth: 140)
            .background(Tokens.paper, in: .rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
        .disabled(model.phase == .playing)
        .accessibilityLabel(title)
    }
}

/// "pho·TOG·ra·phy": the stressed syllable in capitals and full ink, the rest lighter.
struct StressedWord: View {
    let word: StressWord

    var body: some View {
        word.syllables.enumerated().reduce(Text("")) { text, pair in
            let (i, s) = pair
            let dot = i == 0 ? Text("") : Text("·").foregroundStyle(Tokens.ink.opacity(0.35))
            let syllable = i == word.stress ? Text(s.uppercased()).foregroundStyle(Tokens.ink)
                : Text(s).foregroundStyle(Tokens.ink.opacity(0.55))
            return Text("\(text)\(dot)\(syllable)")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityLabel("\(word.word), stress on \(word.syllables[word.stress])")
    }
}
