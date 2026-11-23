import SwiftUI
import TenazCore

/// Conversation mode: the situation picker (paper), then the live session (`.turn`) and its summary
/// (`.good`). `preset` is for snapshots only.
struct ConversationRoot: View {
    let scenario: ConversationScenario
    let close: () -> Void
    var preset: ConversationModel?

    @Environment(AppEnvironment.self) private var env
    @State private var model: ConversationModel?
    @State private var stage: TenaStage = .juvenile

    var body: some View {
        Group {
            if let model = model ?? preset {
                ConversationSessionView(model: model, stage: stage, close: leave)
            } else {
                ConversationPicker(scenario: scenario,
                                   situations: ConversationCatalog.situations(for: scenario, library: env.content.items,
                                                                              seed: Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0),
                                   start: start, close: close)
            }
        }
        .onAppear {
            if let raw = (try? env.gamification?.state())?.mascot.stage { stage = TenaStage(rawValue: raw) ?? .juvenile }
        }
        .onDisappear { model?.close() }
    }

    private func start(_ situation: ConversationSituation) {
        let db = env.database
        let engine = env.gamification
        let m = ConversationModel(situation: situation, voice: env.voice, transcriber: env.makeTranscriber(),
                                  replier: ClaudeConversationReplier(cli: env.claude)) { state, startedAt in
            guard let db else { return nil }
            return try? ConversationStore(database: db).finish(state, startedAt: startedAt, engine: engine).session.xp
        }
        model = m
        m.begin()
    }

    private func leave() {
        model?.close()
        model = nil
        close()
    }
}
