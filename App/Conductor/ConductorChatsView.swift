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
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedChatRoute: ConductorChatRoute?
    @State private var openedEpicRoute: EpicChatRoute?
    @State private var showingCloseConfirm = false
    @State private var showAllEpics = false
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
    }

    var body: some View {
        Group {
            if !model.epics.hasLoaded && !model.chats.hasLoaded
                && model.epics.rows.isEmpty && model.chats.chats.isEmpty
            {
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

    private var visibleEpics: [EpicChatRow] {
        if showAllEpics {
            return model.epics.rows
        }
        return Array(model.epics.rows.prefix(8))
    }

    private var showsEpicSection: Bool {
        !model.epics.rows.isEmpty || model.epics.error != nil
    }

    private var listContent: some View {
        List {
            if showsEpicSection {
                sectionHeaderRow(
                    SectionHeaderLabel(
                        title: "Epic Chats",
                        count: "\(model.epics.rows.count) open"
                    ),
                    top: 12
                )
                if let error = model.epics.error {
                    InlineErrorLine(text: error)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(visibleEpics) { row in
                    epicButton(row)
                }
                if model.epics.rows.count > 8 && !showAllEpics {
                    showAllRow
                }
            }
            if let error = model.chats.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !conductorChats.isEmpty {
                sectionHeaderRow(SectionHeaderLabel(title: "Conductor Chats"), top: 4)
                ForEach(conductorChats, id: \.sessionId) { ref in
                    chatButton(ref)
                }
            }
            if !decisionChats.isEmpty {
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
            await model.load()
        }
    }

    private func sectionHeaderRow(_ label: SectionHeaderLabel, top: CGFloat) -> some View {
        label
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var showAllRow: some View {
        Button {
            showAllEpics = true
        } label: {
            Text("Show all \(model.epics.rows.count)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func epicButton(_ row: EpicChatRow) -> some View {
        Button {
            openedEpicRoute = EpicChatRoute(
                id: row.id,
                key: row.key ?? "",
                title: row.title,
                mode: row.mode
            )
        } label: {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                epicRow(row, now: context.date)
            }
        }
        .buttonStyle(.plain)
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

    private func epicRow(_ row: EpicChatRow, now: Date) -> some View {
        let meta = EpicChatText.listLine(
            mode: row.mode,
            running: row.running,
            done: row.done,
            counted: row.counted,
            decisions: row.decisions,
            hasBrief: row.hasBrief,
            hasOpenSession: row.hasOpenSession,
            repliedAt: row.repliedAt,
            now: now
        )
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(modeDotColor(row.mode))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                if let key = row.key, !key.isEmpty {
                    Text(key)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(modeKeyColor(row.mode))
                        .lineLimit(1)
                }
                Text(row.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                modePill(row.mode)
            }
            Text(meta)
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

    private func modePill(_ mode: EpicMode) -> SourceBadge {
        switch mode {
        case .autopilot:
            return SourceBadge(text: "autopilot", style: .primary)
        case .standard:
            return SourceBadge(text: "standard", style: .success)
        case .paused:
            return SourceBadge(text: "paused", style: .neutral)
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
