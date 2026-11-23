import SwiftUI
import TenazCore

/// Pronunciation mode's root: builds one session for the drill from the bundled content, the shared
/// voice and a transcriber of its own, and saves the session when it ends or the learner leaves.
/// `preview` is a fixed model for snapshots.
struct PronunciationRoot: View {
    let drill: PronunciationDrill
    let close: () -> Void
    var preview: PronunciationModel?

    @Environment(AppEnvironment.self) private var env
    @State private var model: PronunciationModel?

    var body: some View {
        Group {
            if let model = preview ?? model {
                PronunciationScreen(model: model, close: leave)
            } else {
                Color.clear.flood(.turn)
            }
        }
        .task {
            guard preview == nil, model == nil else { return }
            let m = makeModel()
            model = m
            await m.begin()
        }
        .onDisappear { model?.close() }
    }

    private func leave() {
        model?.close()
        close()
    }

    private func makeModel() -> PronunciationModel {
        let content = PronunciationRoot.bundledContent
        return PronunciationModel(drill: drill, content: content, lines: env.content.items(of: .listenRepeat),
                                  transcriber: env.makeTranscriber(),
                                  player: ModelPlayer(voice: env.voice, cache: env.paths.audioCache),
                                  recorder: LaunchArguments.current.isAutomation ? nil : TakeRecorder(),
                                  store: env.database.map(PronunciationStore.init(database:)), engine: env.gamification)
    }

    /// `Content/pronunciation/` from the app bundle (empty when it fails to load).
    static let bundledContent: PronunciationContent = {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("Content") else { return PronunciationContent() }
        do { return try PronunciationContent.load(from: root) } catch {
            NSLog("Tenaz: pronunciation content: \(error)")
            return PronunciationContent()
        }
    }()
}
