import SwiftUI
import ConductorCore

@MainActor
struct EpicSessionsSheet: View {
    @ObservedObject var model: EpicChatModel

    @Environment(\.dismiss) private var dismiss

    private var sessions: [ConductorSessionEntry] {
        model.chat.sessions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if sessions.isEmpty {
                        Text("No sessions yet.")
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(sessions.indices, id: \.self) { index in
                        sessionRow(sessions[index], number: sessions.count - index)
                    }
                    HStack(spacing: 8) {
                        CompactButton(
                            title: "Compact chat",
                            height: .large,
                            style: .plain,
                            expands: true
                        ) {
                            dismiss()
                            Task { @MainActor in
                                await model.compact()
                            }
                        }
                        .disabled(!model.chat.canCompact)
                        CompactButton(
                            title: "Start fresh chat",
                            height: .large,
                            style: .primary,
                            expands: true
                        ) {
                            dismiss()
                            Task { @MainActor in
                                if model.chat.isPast {
                                    await model.openActive()
                                    guard model.chat.error == nil else {
                                        return
                                    }
                                }
                                guard !model.chat.turnInProgress else {
                                    return
                                }
                                await model.startNewChat()
                            }
                        }
                        .disabled(model.chat.turnInProgress)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Autopilot Sessions")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Spacer(minLength: 8)
                CompactButton(title: "Done", height: .small, style: .plain) {
                    dismiss()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private func sessionRow(_ session: ConductorSessionEntry, number: Int) -> some View {
        Button {
            dismiss()
            Task { @MainActor in
                if session.isOpen {
                    await model.openActive()
                } else {
                    await model.openSession(id: session.id)
                }
            }
        } label: {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                sessionCard(session, number: number, now: context.date)
            }
        }
        .buttonStyle(.plain)
    }

    private func sessionCard(
        _ session: ConductorSessionEntry,
        number: Int,
        now: Date
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(session.isOpen ? Theme.primary : Theme.mutedForeground.opacity(0.45))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(cardTitle(session, number: number))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 8)
                SourceBadge(
                    text: session.isOpen ? "open" : "closed",
                    style: session.isOpen ? .primary : .neutral
                )
            }
            Text(metaText(session, now: now))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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

    private func cardTitle(_ session: ConductorSessionEntry, number: Int) -> String {
        let base = "Session #\(number)"
        guard let title = session.title?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !title.isEmpty
        else {
            return base
        }
        return "\(base) · \(title)"
    }

    private func metaText(_ session: ConductorSessionEntry, now: Date) -> String {
        let turns = "\(session.turns) turns"
        if session.isOpen {
            if let date = session.lastTurnAt ?? session.openedAt {
                let age = AgeFormatter.text(from: date, now: now)
                return "\(turns) · active \(age) ago"
            }
            return turns
        }
        if let date = session.closedAt ?? session.lastTurnAt ?? session.openedAt {
            return "\(turns) · \(Self.dayFormatter.string(from: date))"
        }
        return turns
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter
    }()
}
