import SwiftUI
import TenazCore

/// A drill on a flood: yellow while it is your turn, mint / coral after an attempt, mint at the end.
struct PronunciationScreen: View {
    let model: PronunciationModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: Tokens.Space.l)
            if model.phase == .done, let summary = model.summary {
                DrillDoneView(drill: model.drill, summary: summary, close: close)
            } else if model.steps.isEmpty {
                Text("Nothing to practise here yet.").font(Typography.title).foregroundStyle(Tokens.ink)
            } else {
                DrillStage(model: model)
                Spacer(minLength: Tokens.Space.l)
                DrillActions(model: model)
            }
            Spacer(minLength: Tokens.Space.l)
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .flood(flood)
    }

    private var flood: Flood {
        switch model.phase {
        case .done: .good
        case let .result(f): f.good.map { $0 ? .good : .fix } ?? .turn
        default: .turn
        }
    }

    private var header: some View {
        HStack(spacing: Tokens.Space.l) {
            Button("Practice", systemImage: "chevron.left", action: close)
                .buttonStyle(.ink)
                .keyboardShortcut(.cancelAction)
            if model.phase != .done {
                SessionSegments(answered: model.index, total: model.steps.count)
                if model.drill == .minimalPairs, let current = model.pairSet {
                    Menu(current.title) {
                        ForEach(model.content.pairSets) { set in
                            Button("\(set.title)  \(set.sounds)") { Task { await model.selectPairSet(set.id) } }
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.ink)
                    .fixedSize()
                    .accessibilityLabel("Sound contrast: \(current.title)")
                }
            } else {
                Spacer()
            }
        }
    }
}
