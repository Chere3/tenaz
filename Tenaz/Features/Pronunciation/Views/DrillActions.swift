import SwiftUI
import TenazCore

/// The bottom row: one ink pill for the main action, text buttons for the rest.
struct DrillActions: View {
    @Bindable var model: PronunciationModel
    @FocusState private var typing: Bool

    var body: some View {
        if let step = model.step {
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                if case .result = model.phase {
                    resultRow
                } else if step.speaks {
                    speakRow(step)
                } else {
                    secondary("Hear it again", "speaker.wave.2") { await model.playModel() }
                        .disabled(model.phase == .playing)
                }
                if step.speaks, !model.micReady { micLine }
            }
        }
    }

    private var resultRow: some View {
        HStack(spacing: Tokens.Space.l) {
            pill("Next") { await model.next() }
            if model.step?.speaks == true {
                secondary("Try again", "arrow.counterclockwise") { model.retry() }
                    .keyboardShortcut("r", modifiers: .command)
            }
            if model.step?.speaks == true, model.step?.isReadAloud == false {
                secondary("Hear Tena", "speaker.wave.2") { await model.playModel() }
            }
            if model.hasTake {
                secondary("Hear yourself", "person.wave.2") { await model.playTake() }
            }
        }
    }

    @ViewBuilder
    private func speakRow(_ step: DrillStep) -> some View {
        HStack(spacing: Tokens.Space.l) {
            if model.phase == .listening {
                pill("Done") { model.stopListening() }
            } else if model.micReady {
                pill("Say it") { await model.listen() }
                    .disabled(model.phase == .playing || model.phase == .analysing)
            } else if case .shadow = step {
                TextField("Type what Tena said", text: $model.typed)
                    .textFieldStyle(.plain)
                    .font(Typography.title)
                    .padding(.horizontal, Tokens.Space.m)
                    .frame(width: 420, height: 62)
                    .background(Tokens.paper, in: .rect(cornerRadius: 24))
                    .focused($typing)
                    .onSubmit { model.submitTyped() }
                pill("Check") { model.submitTyped() }
                    .disabled(model.typed.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                pill("Skip") { await model.next() }
            }
            if model.phase != .listening, !step.isReadAloud {
                secondary("Hear Tena", "speaker.wave.2") { await model.playModel() }
                    .disabled(model.phase == .playing)
            } else if model.phase != .listening {
                secondary("Hear it read", "speaker.wave.2") { await model.playModel() }
                    .disabled(model.phase == .playing)
            }
        }
    }

    private var micLine: some View {
        HStack(spacing: Tokens.Space.s) {
            Image(systemName: "mic.slash")
            Text(micText)
            if model.micStatus == .notAsked {
                Button("Set up microphone") { Task { await model.requestMicrophone() } }
                    .buttonStyle(.ink)
            }
        }
        .font(Typography.label)
        .foregroundStyle(Tokens.ink.opacity(0.75))
    }

    private var micText: String {
        switch model.micStatus {
        case .denied: "Microphone or speech recognition is off in System Settings, so speaking steps can be skipped."
        case let .unavailable(why): why
        case .asking: "Waiting for the system prompt…"
        default: "Speaking needs the microphone. Listening steps work without it."
        }
    }

    private func pill(_ title: String, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: Tokens.Space.s) {
                Text(title)
                KeyCap("Return")
            }
        }
        .buttonStyle(.fat)
        .keyboardShortcut(.defaultAction)
        .frame(width: 200)
    }

    private func secondary(_ title: String, _ symbol: String, action: @escaping () async -> Void) -> some View {
        Button(title, systemImage: symbol) { Task { await action() } }
            .buttonStyle(.ink)
    }
}
