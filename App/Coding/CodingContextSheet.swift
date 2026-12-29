import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct CodingContextSheet: View {
    @ObservedObject var model: CodingChatThreadModel
    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false

    private var chat: CodingChatSummary? {
        model.state.chat
    }

    private var usage: CodingChatUsage? {
        chat?.usage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            windowCard
            fieldsCard
            Spacer(minLength: 0)
            if let error = model.state.error, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("context-sheet-error")
            }
            compactButton
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.popover.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Context")
                .font(.headline)
                .foregroundStyle(Theme.foreground)
            Spacer(minLength: 8)
            Button("Done") {
                dismiss()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .frame(minHeight: 44)
        }
    }

    private var windowCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Context Window")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                Spacer(minLength: 8)
                if let usage,
                   let line = CodingUsageText.contextLine(usage)
                {
                    Text(line)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                }
            }
            if let fraction = usage?.contextFraction {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.accent)
                        Capsule()
                            .fill(Theme.primary)
                            .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                    }
                }
                .frame(height: 8)
            } else {
                Text("No context reported yet")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
            }
            Text(CodingUsageText.detailLine(usage, turns: chat?.turns ?? 0))
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private var fieldsCard: some View {
        VStack(spacing: 0) {
            fieldRow("Repository", repositoryText)
            fieldDivider
            fieldRow("Branch", branchText)
            fieldDivider
            fieldRow("Workspace", workspaceText)
            fieldDivider
            fieldRow("Harness", harnessText)
        }
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private var fieldDivider: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(height: 1)
    }

    private func fieldRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 8)
            Text(value)
                .font(.footnote)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 44)
    }

    private var compactButton: some View {
        Button {
            compact()
        } label: {
            Group {
                if model.state.isCompacting || isWorking {
                    ProgressView()
                } else {
                    Text("Compact context")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primaryForeground)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.primary)
        )
        .disabled(!model.state.canCompact || model.state.isCompacting || isWorking)
        .opacity(model.state.canCompact ? 1 : 0.5)
    }

    private var repositoryText: String {
        let path = (chat?.cwd ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            return "—"
        }
        let folder = URL(fileURLWithPath: path).lastPathComponent
        return folder.isEmpty ? "—" : folder
    }

    private var branchText: String {
        guard let branch = chat?.branch?.trimmingCharacters(in: .whitespacesAndNewlines),
              !branch.isEmpty
        else {
            return "—"
        }
        return branch
    }

    private var workspaceText: String {
        (chat?.isolated ?? false) ? "Isolated worktree" : "Shared folder"
    }

    private var harnessText: String {
        let name = (chat?.harness ?? .unknown("")).displayName
        return name.isEmpty ? "—" : name
    }

    private func compact() {
        guard !isWorking, model.state.canCompact, !model.state.isCompacting else {
            return
        }
        isWorking = true
        Task { @MainActor in
            await model.compact()
            isWorking = false
            if model.state.error == nil {
                dismiss()
            }
        }
    }
}
