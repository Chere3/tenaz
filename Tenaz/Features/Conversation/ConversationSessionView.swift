import SwiftUI
import TenazCore

/// The live conversation on the `.turn` flood: progress segments, the last few turns as plain text on
/// hairline rules (Tena's current line is the hero), recasts under your turns, and the answer sheet
/// with the talk pill (tap = talk until silence, hold = talk until release, or cut Tena off) and a
/// typing field. Tena stands bottom right, cropped by the window edge. Ends in the summary (`.good`).
struct ConversationSessionView: View {
    let model: ConversationModel
    let stage: TenaStage
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let column: CGFloat = 540

    var body: some View {
        Group {
            if model.state.phase == .done {
                ConversationSummaryView(state: model.state, xp: model.xp, stage: stage, close: close)
            } else {
                live
            }
        }
        .animation(Motion.animation(.pop, reduceMotion: reduceMotion), value: model.state.phase == .done)
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            header
            ConversationTranscript(state: model.state)
            Spacer(minLength: 0)
            ConversationStatusLine(model: model)
            ConversationAnswerSheet(model: model)
        }
        .frame(width: Self.column, alignment: .leading)
        .padding(.leading, 56)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            BleedTena(mood: mood, stage: stage, corner: .bottomTrailing, heightShare: 0.62, textEdge: 56 + Self.column)
        }
        .clipped()
        .flood(.turn)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            HStack {
                Button("End", systemImage: "xmark", action: model.end)
                    .buttonStyle(.ink)
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.state.isFinished)
                Spacer()
                Text(model.state.situation.title)
                    .font(Typography.label)
                    .foregroundStyle(Tokens.ink)
            }
            SessionSegments(answered: model.state.learnerTurns, total: model.state.situation.maxTurns)
                .frame(height: 6)
        }
    }

    private var mood: TenaMood {
        switch model.state.phase {
        case .tenaSpeaking: .happy
        case .listening, .preparing: model.micOpen ? .curious : .focused
        case .thinking, .summarizing: .curious
        case .failed: .neutral
        case .done: .proud
        }
    }
}

/// The last turns as text. Tena's latest line is big Fraunces; your turns are sans with their recasts.
private struct ConversationTranscript: View {
    let state: ConversationState

    var body: some View {
        let last = state.turns.lastIndex { $0.speaker == .tena } ?? 0
        let earlier = Array(state.turns.indices.filter { $0 != last }.suffix(2))
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            ForEach(earlier, id: \.self) { i in
                turn(state.turns[i])
                Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
            }
            Text(state.turns[last].text)
                .font(Typography.display(state.turns[last].text.count > 160 ? 22 : 30, weight: 800))
                .foregroundStyle(Tokens.ink)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(9)
                .accessibilityLabel("Tena: \(state.turns[last].text)")
        }
    }

    @ViewBuilder private func turn(_ t: ConversationTurn) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            Text(t.speaker == .tena ? "Tena" : (t.typed ? "You (typed)" : "You"))
                .font(Typography.label)
                .foregroundStyle(Tokens.brand)
            Text(t.text)
                .font(Typography.body)
                .foregroundStyle(Tokens.ink)
                .lineLimit(3)
            ForEach(t.corrections, id: \.self) { c in
                ConversationRecast(correction: c)
            }
        }
    }
}

/// A gentle recast: glyph + "Try" + the better phrase, then why.
struct ConversationRecast: View {
    let correction: ConversationCorrection

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.xs) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            let better = Text("“\(correction.better)”").font(Typography.labelBold)
            Text("Try \(better)\(correction.why.isEmpty ? "" : "  \(correction.why)")")
                .font(Typography.label)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Tokens.ink)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Instead of \(correction.said), try \(correction.better). \(correction.why)")
    }
}

/// One line saying whose turn it is, with the partial transcript, the TOEFL clock or the retry.
private struct ConversationStatusLine: View {
    let model: ConversationModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
            Image(systemName: glyph)
                .font(.system(size: 15, weight: .semibold))
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.title)
                .lineLimit(2)
            if case .failed = model.state.phase {
                Button("Try again", action: model.retry)
                    .buttonStyle(.ink)
            }
            if let s = model.secondsLeft {
                Spacer()
                Text("\(s) s")
                    .font(Typography.numeric(22))
                    .accessibilityLabel("\(s) seconds left")
            }
        }
        .foregroundStyle(Tokens.ink)
    }

    private var glyph: String {
        switch model.state.phase {
        case .tenaSpeaking: "speaker.wave.2"
        case .preparing: "timer"
        case .listening: model.micOpen ? "waveform" : "mic"
        case .thinking, .summarizing: "ellipsis"
        case .failed: "exclamationmark.bubble"
        case .done: "checkmark"
        }
    }

    private var text: String {
        switch model.state.phase {
        case .tenaSpeaking: return "Tena is talking. Cut in any time."
        case .preparing: return "Prepare your answer. The mic opens when the clock ends."
        case .listening:
            if model.micOpen {
                let p = model.transcriber.partial
                return p.isEmpty ? "Listening…" : p
            }
            if model.heardNothing { return "I didn't hear anything. Talk or type." }
            return model.micReady ? "Your turn. Talk or type." : "Your turn. Type your answer."
        case let .thinking(attempt): return attempt > 1 ? "Still thinking…" : "Tena is thinking…"
        case let .failed(why): return why
        case .summarizing: return "Putting your summary together…"
        case .done: return "Done."
        }
    }
}

/// The paper answer sheet: typing field (Return sends) and the talk pill.
private struct ConversationAnswerSheet: View {
    @Bindable var model: ConversationModel
    @Environment(\.isSnapshot) private var isSnapshot
    @State private var pressedAt: Date?

    var body: some View {
        VStack(spacing: Tokens.Space.s) {
            HStack(spacing: Tokens.Space.s) {
                field
                Button("Send", systemImage: "arrow.up", action: model.sendTyped)
                    .buttonStyle(.ink)
                    .disabled(model.draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, Tokens.Space.m)
            .padding(.vertical, Tokens.Space.s)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet).fill(Tokens.paper))
            if model.micReady { pill }
        }
    }

    @ViewBuilder private var field: some View {
        if isSnapshot {
            Text(model.draft.isEmpty ? "Type instead…" : model.draft)
                .font(Typography.body)
                .foregroundStyle(model.draft.isEmpty ? Tokens.brand.opacity(0.6) : Tokens.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            TextField("Type instead…", text: $model.draft)
                .textFieldStyle(.plain)
                .font(Typography.body)
                .foregroundStyle(Tokens.ink)
                .onSubmit(model.sendTyped)
        }
    }

    /// Tap: talk until silence. Hold: talk until release. While Tena talks: cut her off and talk.
    private var pill: some View {
        HStack(spacing: Tokens.Space.s) {
            Image(systemName: model.micOpen ? "stop.fill" : "mic.fill")
            Text(pillTitle)
            KeyCap("⌥ Space")
        }
        .font(Typography.button)
        .foregroundStyle(Tokens.paper)
        .frame(maxWidth: .infinity, minHeight: Tokens.pillHeight)
        .background(Capsule().fill(Tokens.ink.opacity(canTalk ? 1 : 0.22)))
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: .infinity, perform: {}, onPressingChanged: pressing)
        .background {
            Button("Talk", action: model.talk)
                .keyboardShortcut(.space, modifiers: .option)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pillTitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: pillTitle, model.talk)
    }

    private var canTalk: Bool {
        switch model.state.phase {
        case .tenaSpeaking, .preparing, .listening: true
        default: false
        }
    }

    private var pillTitle: String {
        if model.micOpen { return "Done" }
        switch model.state.phase {
        case .tenaSpeaking, .preparing: return "Cut in and talk"
        default: return "Hold or tap to talk"
        }
    }

    private func pressing(_ down: Bool) {
        guard canTalk else { return }
        if down {
            pressedAt = .now
            model.talk()
        } else if let start = pressedAt {
            pressedAt = nil
            // A hold ends the turn on release; a tap leaves the mic open until silence.
            if Date.now.timeIntervalSince(start) > 0.45 { model.release() }
        }
    }
}
