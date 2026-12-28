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
    @State private var showingNewChat = false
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
                        showingNewChat = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New coding chat")
                }
            }
            .sheet(isPresented: $showingNewChat) {
                NewCodingChatSheet(model: model) { created in
                    openedRoute = CodingChatRoute(id: created.id, title: created.label)
                }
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
                isUnseen: model.state.unseenIDs.contains(chat.id)
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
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
                showingNewChat = true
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
