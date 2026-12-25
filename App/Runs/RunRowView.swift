import SwiftUI
import ConductorCore

@MainActor
struct RunRowView: View {
    let run: RunRow
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(run.issueIdentifier)
                    .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                if let title = run.title, !title.isEmpty {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if !metadataText.isEmpty {
                Text(metadataText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private var dotColor: Color {
        if run.isNeedsYou {
            return Theme.needsYou
        }
        if run.running || run.activity == .working {
            return Theme.success
        }
        return Theme.mutedForeground
    }

    private var metadataText: String {
        var parts: [String] = []
        if let agent = run.agent, !agent.isEmpty {
            parts.append(agent)
        }
        if let host = run.host, !host.isEmpty {
            parts.append(host)
        }
        if let elapsed = elapsedText {
            parts.append(elapsed)
        }
        if let status = run.status, !status.isEmpty {
            parts.append(status)
        }
        return parts.joined(separator: " · ")
    }

    private var elapsedText: String? {
        if run.running {
            guard let startedAt = run.startedAt else {
                return nil
            }
            return Self.ageText(max(0, now.timeIntervalSince(startedAt)))
        }
        if let finishedAt = run.finishedAt {
            return "\(Self.ageText(max(0, now.timeIntervalSince(finishedAt)))) ago"
        }
        if let startedAt = run.startedAt {
            return Self.ageText(max(0, now.timeIntervalSince(startedAt)))
        }
        return nil
    }

    private static func ageText(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        if seconds < 60 {
            return "\(seconds)s"
        }
        if seconds < 3_600 {
            return "\(seconds / 60)m"
        }
        if seconds < 86_400 {
            return "\(seconds / 3_600)h"
        }
        return "\(seconds / 86_400)d"
    }
}
