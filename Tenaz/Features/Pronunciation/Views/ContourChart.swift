import SwiftUI

/// Two pitch contours on one time axis: the model (dashed) and the learner (solid). Semitones
/// around each speaker's own middle, so a deep and a high voice compare.
struct ContourChart: View {
    let model: [Double]
    let learner: [Double]?
    var modelName = "Tena"

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            Canvas { ctx, size in
                let all = model + (learner ?? [])
                let lo = min(-3, all.min() ?? 0), hi = max(3, all.max() ?? 0)
                func path(_ v: [Double]) -> Path {
                    Path { p in
                        for (i, y) in v.enumerated() {
                            let pt = CGPoint(x: size.width * CGFloat(i) / CGFloat(max(1, v.count - 1)),
                                             y: size.height * CGFloat(1 - (y - lo) / (hi - lo)))
                            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                        }
                    }
                }
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: size.height)); $0.addLine(to: CGPoint(x: size.width, y: size.height)) },
                           with: .color(Tokens.ink.opacity(0.12)), lineWidth: 1)
                ctx.stroke(path(model), with: .color(Tokens.ink.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [2, 7]))
                if let learner {
                    ctx.stroke(path(learner), with: .color(Tokens.ink), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 120)
            Text(learner == nil ? "dotted: \(modelName) · your pitch could not be measured" : "dotted: \(modelName) · solid: you")
            .font(Typography.label)
            .foregroundStyle(Tokens.ink.opacity(0.7))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(learner == nil ? "Model pitch line only" : "Your pitch line against the model")
    }
}
