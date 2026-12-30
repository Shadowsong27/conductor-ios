import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct CodingStatusRow: View {
    let live: LiveTurn?
    let startedAt: Date?
    var label: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            PulseDot()
            Text(label ?? CodingTurnStatus.label(for: live))
                .chatFont(.meta)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if let startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CodingTurnStatus.elapsedText(context.date.timeIntervalSince(startedAt)))
                        .chatFont(.meta, mono: true)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
