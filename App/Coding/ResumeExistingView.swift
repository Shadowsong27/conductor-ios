import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct ResumeExistingView: View {
    @ObservedObject var model: ResumeExistingModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                searchField
                harnessPills
                if let error = model.errorText {
                    InlineErrorLine(text: error)
                }
                if model.isLoading && !model.hasLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    listContent
                }
                if model.pastedSessionId != nil {
                    pastedFolderField
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .background(Theme.popover.ignoresSafeArea())
        .task {
            await model.load()
        }
    }

    private var searchField: some View {
        TextField(
            "Search or paste conversation / session ID…",
            text: Binding(
                get: { model.state.query },
                set: { model.setQuery($0) }
            )
        )
        .font(.system(size: 12.5, design: .monospaced))
        .foregroundStyle(Theme.foreground)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .accessibilityLabel("Search or paste conversation ID")
    }

    private var harnessPills: some View {
        HStack(spacing: 6) {
            ForEach(ResumeHarnessFilter.allCases, id: \.rawValue) { filter in
                FilterPill(
                    title: harnessTitle(filter),
                    isActive: model.state.harnessFilter == filter
                ) {
                    model.setHarnessFilter(filter)
                }
            }
        }
    }

    @ViewBuilder
    private var listContent: some View {
        if model.visible.isEmpty {
            Text("No host sessions to resume")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
        } else {
            VStack(spacing: 0) {
                ForEach(model.visible, id: \.sessionId) { session in
                    pickRow(
                        session,
                        isSelected: model.state.selection == session.sessionId
                    )
                    if model.visible.last?.sessionId != session.sessionId {
                        Rectangle()
                            .fill(Theme.border)
                            .frame(height: 1)
                    }
                }
            }
            .background(Theme.card)
            .clipShape(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
        }
    }

    private func pickRow(
        _ session: ExternalCodingSession,
        isSelected: Bool
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Button {
                model.select(session.sessionId)
            } label: {
                pickRowContent(session, isSelected: isSelected, now: context.date)
            }
            .buttonStyle(.plain)
        }
    }

    private func pickRowContent(
        _ session: ExternalCodingSession,
        isSelected: Bool,
        now: Date
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .strokeBorder(
                        isSelected ? Theme.primary : Theme.border,
                        lineWidth: 1.5
                    )
                    .frame(width: 16, height: 16)
                if isSelected {
                    Circle()
                        .fill(Theme.primary)
                        .frame(width: 8, height: 8)
                }
            }
            .frame(width: 16, height: 16)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    SourceBadge(text: session.harness.rawValue, style: .neutral)
                    if session.inHerdr {
                        SourceBadge(text: "in herdr", style: .live)
                    }
                    if session.codingChatId != nil {
                        SourceBadge(text: "open", style: .primary)
                    }
                }
                Text(metaText(session, now: now))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(isSelected ? Theme.pickRowSelectedBackground : Color.clear)
        .contentShape(Rectangle())
    }

    private var pastedFolderField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("FOLDER")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
            TextField(
                "/absolute/folder",
                text: Binding(
                    get: { model.state.folder },
                    set: { model.setFolder($0) }
                )
            )
            .font(.system(size: 12.5, design: .monospaced))
            .foregroundStyle(Theme.foreground)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .accessibilityLabel("Folder for pasted session ID")
        }
    }

    private func harnessTitle(_ filter: ResumeHarnessFilter) -> String {
        switch filter {
        case .all:
            return "All"
        case .agy:
            return "Antigravity"
        case .codex:
            return "Codex"
        case .claude:
            return "Claude"
        }
    }

    private func metaText(_ session: ExternalCodingSession, now: Date) -> String {
        let shortId = String(session.sessionId.prefix(8))
        let folder: String
        if let cwd = session.cwd?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !cwd.isEmpty
        {
            let last = URL(fileURLWithPath: cwd).lastPathComponent
            folder = last.isEmpty ? "no folder" : last
        } else {
            folder = "no folder"
        }
        let age = AgeFormatter.text(from: session.updatedAt, now: now)
        return "\(shortId) · \(folder) · \(age)"
    }
}
