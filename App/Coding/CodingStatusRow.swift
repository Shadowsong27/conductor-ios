import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct CodingStatusRow: View {
    let live: LiveTurn?
    let startedAt: Date?
    var label: String? = nil

    var body: some View {
        if let label {
            plainRow(label)
        } else {
            cardRow
        }
    }

    private func plainRow(_ label: String) -> some View {
        HStack(spacing: 8) {
            PulseDot()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Self.plainText(label, startedAt: startedAt, now: context.date))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cardRow: some View {
        HStack(spacing: 8) {
            PulseDot()
            Text(CodingTurnStatus.label(for: live))
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if let startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CodingTurnStatus.elapsedText(context.date.timeIntervalSince(startedAt)))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    static func plainText(_ label: String, startedAt: Date?, now: Date) -> String {
        guard let startedAt else {
            return label
        }
        let total = max(0, Int(now.timeIntervalSince(startedAt)))
        let clock = String(format: "%d:%02d", total / 60, total % 60)
        return "\(label) · \(clock)"
    }
}
