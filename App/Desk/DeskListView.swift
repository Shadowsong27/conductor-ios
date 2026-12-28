import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct DeskListView: View {
    @StateObject private var model: DeskModel
    @Environment(\.scenePhase) private var scenePhase
    private let credentials: ServerCredentials
    private let transport: HTTPTransport
    private let onSummaryRefresh: () -> Void

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport(),
        onSummaryRefresh: @escaping () -> Void
    ) {
        self.credentials = credentials
        self.transport = transport
        self.onSummaryRefresh = onSummaryRefresh
        _model = StateObject(
            wrappedValue: DeskModel(
                credentials: credentials,
                onSummaryRefresh: onSummaryRefresh,
                transport: transport
            )
        )
    }

    var body: some View {
        Group {
            if model.state.isLoading && !model.state.hasLoaded && model.state.decisions.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                listContent
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            await model.load()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { @MainActor in
                    await model.load()
                }
            }
        }
    }

    private var listContent: some View {
        List {
            if let error = model.state.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let notice = model.state.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(Theme.needsYou)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if model.state.decisions.isEmpty {
                if model.state.hasLoaded && model.state.error == nil {
                    emptyStateRow
                }
            } else {
                ForEach(model.state.decisions, id: \.id) { decision in
                    NavigationLink {
                        DecisionDetailView(
                            model: model,
                            decision: decision,
                            credentials: credentials,
                            transport: transport
                        )
                    } label: {
                        decisionRow(decision)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            if model.state.awaitingBrief > 0 {
                Text("\(model.state.awaitingBrief) more waiting for a brief")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await model.load()
            onSummaryRefresh()
        }
    }

    private var emptyStateRow: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28))
                .foregroundStyle(Theme.mutedForeground)
            Text("Nothing waiting")
                .font(.headline)
                .foregroundStyle(Theme.mutedForeground)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func decisionRow(_ decision: DeskDecision) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(Theme.needsYou)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(decision.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let chat = decision.chat {
                    Image(systemName: "bubble.left.fill")
                        .font(.caption)
                        .foregroundStyle(
                            chat.turnInProgress ? Theme.needsYou : Theme.mutedForeground
                        )
                        .accessibilityLabel(
                            chat.turnInProgress ? "Conductor replying" : "Has chat"
                        )
                }
            }
            Text(metadataText(decision))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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

    private func metadataText(_ decision: DeskDecision) -> String {
        var parts: [String] = []
        if let key = decision.projectKey, !key.isEmpty {
            parts.append(key)
        }
        let kind = decisionKindText(decision)
        if !kind.isEmpty {
            parts.append(kind)
        }
        if let filed = decision.oldestFiledAt {
            parts.append(relativeAge(filed))
        }
        return parts.joined(separator: " · ")
    }

    private func relativeAge(_ date: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 60 {
            return "\(seconds)s"
        }
        if seconds < 3600 {
            return "\(seconds / 60)m"
        }
        if seconds < 86_400 {
            return "\(seconds / 3600)h"
        }
        return "\(seconds / 86_400)d"
    }
}

func decisionKindText(_ decision: DeskDecision) -> String {
    if decision.cardKind == "work_order" {
        return "work order"
    }
    return decision.kind
}
