import Foundation
import SwiftUI
import ConductorCore

private struct CodingChatRoute: Identifiable, Hashable {
    let id: String
    let title: String
}

@MainActor
struct CodingChatsView: View {
    @ObservedObject var model: CodingChatsModel
    private let credentials: ServerCredentials
    private let store: CredentialStore
    private let transport: HTTPTransport
    @State private var openedRoute: CodingChatRoute?
    @State private var showingSheet = false
    @State private var sheetMode: CodingChatSheetMode = .new
    @State private var pendingClose: CodingChatSummary?
    @State private var closedExpanded = false

    init(
        credentials: ServerCredentials,
        model: CodingChatsModel,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.credentials = credentials
        self._model = ObservedObject(wrappedValue: model)
        self.store = store
        self.transport = transport
    }

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .task {
                await model.load()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        openSheet(.new)
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New coding chat")
                }
            }
            .sheet(isPresented: $showingSheet) {
                NewCodingChatSheet(
                    model: model,
                    credentials: credentials,
                    transport: transport,
                    initialMode: sheetMode,
                    onCreated: { created in
                        openedRoute = CodingChatRoute(id: created.id, title: created.label)
                    },
                    onOpenExisting: { chatId, title in
                        openedRoute = CodingChatRoute(id: chatId, title: title)
                    }
                )
            }
            .navigationDestination(item: $openedRoute) { route in
                CodingChatThreadView(
                    chatId: route.id,
                    title: route.title,
                    credentials: credentials,
                    store: store,
                    transport: transport,
                    onMarkSeen: { id, lastTurnAt in
                        model.markSeen(id: id, lastTurnAt: lastTurnAt)
                    }
                )
            }
            .alert(
                "Close \(pendingClose?.label ?? "")?",
                isPresented: Binding(
                    get: { pendingClose != nil },
                    set: { isPresented in
                        if !isPresented {
                            pendingClose = nil
                        }
                    }
                ),
                presenting: pendingClose
            ) { chat in
                Button("Close", role: .destructive) {
                    pendingClose = nil
                    Task { @MainActor in
                        _ = await model.close(id: chat.id)
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingClose = nil
                }
            } message: { _ in
                Text("The worktree is kept.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.state.isLoading
            && !model.state.hasLoaded
            && model.state.chats.isEmpty
            && model.state.error == nil
        {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            listContent
        }
    }

    private var openChats: [CodingChatSummary] {
        model.state.chats.filter { $0.status != .closed }
    }

    private var closedChats: [CodingChatSummary] {
        model.state.chats.filter { $0.status == .closed }
    }

    private var listContent: some View {
        List {
            actionStripRow
            if let error = model.state.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if openChats.isEmpty && closedChats.isEmpty {
                if model.state.hasLoaded && model.state.error == nil {
                    emptyStateRow
                }
            } else {
                ForEach(openChats, id: \.id) { chat in
                    openChatRow(chat)
                }
                if !closedChats.isEmpty {
                    Section {
                        if closedExpanded {
                            ForEach(closedChats, id: \.id) { chat in
                                chatRow(chat)
                            }
                        }
                    } header: {
                        closedHeader(count: closedChats.count)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await model.load()
        }
    }

    private func openChatRow(_ chat: CodingChatSummary) -> some View {
        chatRow(chat)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if canClose(chat) {
                    Button(role: .destructive) {
                        pendingClose = chat
                    } label: {
                        Text("Close")
                    }
                }
            }
    }

    private func chatRow(_ chat: CodingChatSummary) -> some View {
        Button {
            openedRoute = CodingChatRoute(id: chat.id, title: chat.label)
        } label: {
            CodingChatListRow(
                chat: chat,
                isUnseen: model.state.unseenIDs.contains(chat.id),
                isResumed: model.state.resumedIDs.contains(chat.id)
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var actionStripRow: some View {
        HStack(spacing: 8) {
            stripButton("＋ New Chat", isPrimary: true) {
                openSheet(.new)
            }
            stripButton("↺ Resume Existing", isPrimary: false) {
                openSheet(.existing)
            }
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func stripButton(
        _ title: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isPrimary ? Theme.primaryForeground : Theme.foreground)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(isPrimary ? Theme.primary : Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(isPrimary ? Theme.primary : Theme.border, lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func openSheet(_ mode: CodingChatSheetMode) {
        sheetMode = mode
        showingSheet = true
    }

    private func canClose(_ chat: CodingChatSummary) -> Bool {
        chat.status != .running && chat.status != .closed
    }

    private var emptyStateRow: some View {
        VStack(spacing: 12) {
            Text("No coding chats")
                .font(.headline)
                .foregroundStyle(Theme.mutedForeground)
            Button {
                openSheet(.new)
            } label: {
                Text("New chat")
                    .foregroundStyle(Theme.primaryForeground)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func closedHeader(count: Int) -> some View {
        Button {
            closedExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("Closed (\(count))")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                Image(systemName: closedExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Theme.mutedForeground)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private struct CodingChatListRow: View {
    let chat: CodingChatSummary
    let isUnseen: Bool
    let isResumed: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            rowContent(now: context.date)
        }
    }

    private func rowContent(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if isUnseen {
                    Circle()
                        .fill(Theme.needsYou)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel("New reply")
                }
                Text(chat.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                if let badge = badgeText {
                    SourceBadge(
                        text: badge,
                        style: isResumed ? .primary : .neutral
                    )
                }
                Spacer(minLength: 8)
                Text(chat.status.rawValue)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            if let preview = trimmedPreview {
                Text(preview)
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Text(metadataText(now: now))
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

    private var badgeText: String? {
        let text = isResumed ? "resumed" : chat.harness.rawValue
        return text.isEmpty ? nil : text
    }

    private var statusColor: Color {
        chat.status == .running ? Theme.success : Theme.mutedForeground
    }

    private var trimmedPreview: String? {
        guard let preview = chat.lastPreview?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !preview.isEmpty
        else {
            return nil
        }
        return preview
    }

    private func metadataText(now: Date) -> String {
        var parts: [String] = []
        let harness = chat.harness.rawValue
        if !harness.isEmpty {
            parts.append(harness)
        }
        if !chat.cwd.isEmpty {
            let folder = URL(fileURLWithPath: chat.cwd).lastPathComponent
            if !folder.isEmpty {
                parts.append(folder)
            }
        }
        parts.append(chat.mode.rawValue)
        if let date = chat.updatedAt ?? chat.lastTurnAt ?? chat.createdAt {
            parts.append(AgeFormatter.text(from: date, now: now))
        }
        return parts.joined(separator: " · ")
    }
}
