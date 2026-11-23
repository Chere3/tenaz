import SwiftUI

/// A mode heading and its entries, each a full-width row button on 1 pt ink rules.
struct PracticeModeSection: View {
    let title: String
    let symbol: String
    let entries: [PracticeEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(title, systemImage: symbol)
                .font(Typography.displayM)
                .foregroundStyle(Tokens.ink)
                .padding(.bottom, Tokens.Space.s)
            ForEach(entries) { entry in
                Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
                PracticeEntryRow(entry: entry)
            }
            Rectangle().fill(Tokens.ink.opacity(0.12)).frame(height: 1)
        }
    }
}
