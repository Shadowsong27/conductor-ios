import Foundation
import SwiftUI
import ConductorCore

private struct ConductorChatRoute: Identifiable, Hashable {
    let id: String
    let title: String
}

@MainActor
struct ConductorChatsView: View {
    @StateObject private var model: EpicChatsModel
    /// Counts only (HARN-5398 D3, D11): the decision counts for the badges and chips.
    @StateObject private var quickView: QuickViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedChatRoute: ConductorChatRoute?
    @State private var openedEpicRoute: EpicChatRoute?
    @State private var showingCloseConfirm = false
    @State private var epicFilter: EpicAttentionFilter = .all
    private let credentials: ServerCredentials
    private let transport: HTTPTransport

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport
    ) {
        self.credentials = credentials
        self.transport = transport
        _model = StateObject(
            wrappedValue: EpicChatsModel(
                credentials: credentials,
                transport: transport
            )
        )
        _quickView = StateObject(
            wrappedValue: QuickViewModel(
                client: ConductorAPIClient(
                    baseURL: credentials.serverURL,
                    token: credentials.token,
                    transport: transport
                )
            )
        )
    }

    var body: some View {
        Group {
            if !model.chats.hasLoaded && model.chats.chats.isEmpty
                && model.epics.rows.isEmpty && model.epics.error == nil
            {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                listContent
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            await reload()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { @MainActor in
                    await reload()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    requestNewChat()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("New chat")
                .disabled(!model.chats.hasLoadedSuccessfully || model.chats.isStarting)
            }
        }
        .navigationDestination(item: $openedChatRoute) { route in
            ChatThreadView(
                source: .session(id: route.id),
                credentials: credentials,
                transport: transport,
                title: route.title
            )
        }
        .navigationDestination(item: $openedEpicRoute) { route in
            EpicChatView(
                route: route,
                credentials: credentials,
                transport: transport
            )
        }
        .alert("Start a new main chat?", isPresented: $showingCloseConfirm) {
            Button("Start New Chat") {
                startNewChat()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The open main chat closes.")
        }
    }

    private var conductorChats: [ConductorChatRef] {
        model.chats.chats.filter { $0.kind != "decision" }
    }

    private var decisionChats: [ConductorChatRef] {
        model.chats.chats.filter { $0.kind == "decision" }
    }

    private var showsEpicSection: Bool {
        !model.epics.rows.isEmpty || model.epics.error != nil
    }

    /// Live counts for the chips: All, Needs you, and one chip per mode (board `renderFilterChips`).
    private var chipCounts: [EpicAttentionFilter: Int] {
        EpicModeFilter.chipCounts(rows: model.epics.rows, decisionCounts: quickView.counts.counts)
    }

    /// Every open epic under the chip, grouped by mode under All, waiting epics first. No cap.
    private var epicSections: [EpicModeSection<EpicChatRow>] {
        EpicModeFilter.sections(
            model.epics.rows,
            filter: epicFilter,
            decisionCounts: quickView.counts.counts
        )
    }

    private var listContent: some View {
        VStack(spacing: 0) {
            EpicFilterChipRow(selection: $epicFilter, counts: chipCounts)
            conductorList
        }
    }

    private var conductorList: some View {
        List {
            if showsEpicSection {
                if let error = model.epics.error {
                    InlineErrorLine(text: error)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if epicSections.isEmpty {
                    noMatchRow
                }
                ForEach(epicSections.indices, id: \.self) { index in
                    let section = epicSections[index]
                    if let mode = section.mode {
                        sectionHeaderRow(
                            SectionHeaderLabel(
                                title: modeTitle(mode),
                                count: "\(section.rows.count)",
                                dot: modeDotColor(mode)
                            ),
                            top: index == 0 ? 12 : 8
                        )
                    }
                    ForEach(section.rows) { row in
                        epicButton(row)
                    }
                }
            }
            if epicFilter == .all, let error = model.chats.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if epicFilter == .all, !conductorChats.isEmpty {
                sectionHeaderRow(SectionHeaderLabel(title: "Conductor Chats"), top: 4)
                ForEach(conductorChats, id: \.sessionId) { ref in
                    chatButton(ref)
                }
            }
            if epicFilter == .all, !decisionChats.isEmpty {
                sectionHeaderRow(SectionHeaderLabel(title: "Decision Chats"), top: 4)
                ForEach(decisionChats, id: \.sessionId) { ref in
                    chatButton(ref)
                }
            }
            if model.chats.hasLoaded
                && model.chats.error == nil
                && model.chats.chats.isEmpty
            {
                emptyStateRow
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await reload()
        }
    }

    /// Reloads the lists and the decision counts. The lists never wait on the counts.
    private func reload() async {
        Task { @MainActor in
            await quickView.refresh()
        }
        await model.load()
    }

    private var noMatchRow: some View {
        Text("No epics match this filter.")
            .font(.subheadline)
            .foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: 44)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func sectionHeaderRow(_ label: SectionHeaderLabel, top: CGFloat) -> some View {
        label
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func epicButton(_ row: EpicChatRow) -> some View {
        let waiting = quickView.counts.counts[row.id] ?? 0
        let name = row.key.map { "\($0) \(row.title)" } ?? row.title
        let accessibilityName = waiting > 0
            ? "\(name), \(EpicDecisionCounts.waitingText(waiting))"
            : name
        return Button {
            openedEpicRoute = EpicChatRoute(
                id: row.id,
                key: row.key ?? "",
                title: row.title,
                mode: row.mode
            )
        } label: {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                epicRow(row, now: context.date, waiting: waiting)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityName)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .task(id: model.loadCount) {
            guard model.loadCount > 0 else {
                return
            }
            if row.mode != .paused {
                await model.loadReplyTime(for: row.id)
            }
        }
    }

    private func epicRow(_ row: EpicChatRow, now: Date, waiting: Int) -> some View {
        let badge = EpicDecisionCounts.badgeText(waiting)
        return EpicCardRow(
            key: row.key,
            title: row.title,
            mode: nil,
            secondLine: EpicChatText.listLine(
                mode: row.mode,
                running: row.running,
                done: row.done,
                counted: row.counted,
                decisions: row.decisions,
                hasBrief: row.hasBrief,
                hasOpenSession: row.hasOpenSession,
                repliedAt: row.repliedAt,
                now: now
            ),
            keyColor: modeKeyColor(row.mode),
            dotColor: modeDotColor(row.mode),
            showsChevron: badge == nil,
            badgeText: badge
        )
    }

    private func modeTitle(_ mode: EpicMode) -> String {
        switch mode {
        case .autopilot:
            return "Autopilot"
        case .standard:
            return "Standard"
        case .paused:
            return "Paused"
        }
    }

    private func modeDotColor(_ mode: EpicMode) -> Color {
        switch mode {
        case .autopilot:
            return Theme.primary
        case .standard:
            return Theme.success
        case .paused:
            return Theme.mutedForeground.opacity(0.45)
        }
    }

    private func modeKeyColor(_ mode: EpicMode) -> Color {
        switch mode {
        case .autopilot:
            return Theme.primary
        case .standard:
            return Theme.success
        case .paused:
            return Theme.mutedForeground
        }
    }

    private func chatButton(_ ref: ConductorChatRef) -> some View {
        Button {
            openedChatRoute = ConductorChatRoute(
                id: ref.sessionId,
                title: ref.label
            )
        } label: {
            chatRow(ref)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var emptyStateRow: some View {
        VStack(spacing: 12) {
            Text("No open chats")
                .font(.headline)
                .foregroundStyle(Theme.mutedForeground)
            Button {
                requestNewChat()
            } label: {
                Text("New chat")
                    .foregroundStyle(Theme.primaryForeground)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
            }
            .disabled(model.chats.isStarting)
            .buttonStyle(.borderedProminent)
            .tint(Theme.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func chatRow(_ ref: ConductorChatRef) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(ref.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if ref.open {
                    SourceBadge(text: "open", style: .neutral)
                }
            }
            Text(ref.kind)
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

    private func requestNewChat() {
        if model.needsCloseConfirm {
            showingCloseConfirm = true
        } else {
            startNewChat()
        }
    }

    private func startNewChat() {
        Task { @MainActor in
            guard let id = await model.startNewMainChat() else {
                return
            }
            let title = model.chats.chats.first(where: { $0.sessionId == id })?.label
                ?? "Conductor"
            openedChatRoute = ConductorChatRoute(id: id, title: title)
        }
    }
}
