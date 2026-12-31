import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct DeskListView: View {
    @StateObject private var model: DeskModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedEpicRoute: EpicChatRoute?
    @State private var pushedDecision: DeskDecision?
    @State private var retriedRequestId: UUID?
    @Binding private var deskRequest: DeskRequest?
    private let credentials: ServerCredentials
    private let transport: HTTPTransport
    private let onSummaryRefresh: () -> Void

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport,
        deskRequest: Binding<DeskRequest?>,
        onSummaryRefresh: @escaping () -> Void
    ) {
        self.credentials = credentials
        self.transport = transport
        self._deskRequest = deskRequest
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.state.hasLoaded {
                    SourceBadge(
                        text: "\(model.state.decisions.count) open",
                        style: model.state.decisions.count > 0 ? .warning : .neutral
                    )
                }
            }
        }
        .navigationDestination(item: $openedEpicRoute) { route in
            EpicChatView(
                route: route,
                credentials: credentials,
                transport: transport
            )
        }
        .navigationDestination(isPresented: isShowingPushedDecision) {
            if let pushedDecision {
                DecisionDetailView(
                    model: model,
                    decision: pushedDecision,
                    credentials: credentials,
                    transport: transport
                )
            }
        }
        .onAppear {
            handleDeskRequest()
        }
        .onChange(of: model.state) { _, _ in
            handleDeskRequest()
        }
        .onChange(of: deskRequest) { _, _ in
            handleDeskRequest()
        }
    }

    private var isShowingPushedDecision: Binding<Bool> {
        Binding(
            get: { pushedDecision != nil },
            set: { isShowing in
                if !isShowing {
                    pushedDecision = nil
                }
            }
        )
    }

    /// Consumes a Desk request from an Epic Chat sheet (HARN-5397 D8). The chat is popped first,
    /// because the tab may already be selected with the chat on top of the list. A decision id is
    /// matched only after a load has completed; when it is missing, the list reloads once.
    private func handleDeskRequest() {
        guard let request = deskRequest else {
            return
        }
        openedEpicRoute = nil
        guard model.state.hasLoaded, !model.state.isLoading else {
            return
        }
        guard let decisionId = request.decisionId else {
            deskRequest = nil
            return
        }
        if let decision = model.state.decisions.first(where: { $0.id == decisionId }) {
            deskRequest = nil
            pushedDecision = decision
            return
        }
        if retriedRequestId != request.id {
            retriedRequestId = request.id
            Task { @MainActor in
                await model.load()
            }
            return
        }
        deskRequest = nil
    }

    private var listContent: some View {
        List {
            if let block = model.state.autopilot, let first = block.epics.first {
                Button {
                    openedEpicRoute = EpicChatRoute(
                        id: first.id,
                        key: first.key ?? "",
                        title: first.title,
                        mode: .autopilot
                    )
                } label: {
                    autopilotStrip(block)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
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

    private func autopilotStrip(_ block: AutopilotBlock) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.primary)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.stripTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Text(block.stripMeta)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text("Open chat →")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.primary.opacity(0.45), lineWidth: 1)
        )
        .contentShape(Rectangle())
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
