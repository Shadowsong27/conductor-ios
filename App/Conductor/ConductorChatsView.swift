import Foundation
import SwiftUI
import ConductorCore

private struct ConductorChatRoute: Identifiable, Hashable {
    let id: String
    let title: String
}

@MainActor
struct ConductorChatsView: View {
    @StateObject private var model: ConductorChatsModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedRoute: ConductorChatRoute?
    @State private var showingCloseConfirm = false
    private let credentials: ServerCredentials
    private let transport: HTTPTransport

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.credentials = credentials
        self.transport = transport
        _model = StateObject(
            wrappedValue: ConductorChatsModel(
                credentials: credentials,
                transport: transport
            )
        )
    }

    var body: some View {
        Group {
            if model.state.isLoading && !model.state.hasLoaded && model.state.chats.isEmpty {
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
                .disabled(!model.state.hasLoadedSuccessfully || model.state.isStarting)
            }
        }
        .navigationDestination(item: $openedRoute) { route in
            ChatThreadView(
                source: .session(id: route.id),
                credentials: credentials,
                transport: transport,
                title: route.title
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

    private var listContent: some View {
        List {
            if let error = model.state.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if model.state.chats.isEmpty {
                if model.state.hasLoaded && model.state.error == nil {
                    emptyStateRow
                }
            } else {
                ForEach(model.state.chats, id: \.sessionId) { ref in
                    Button {
                        openedRoute = ConductorChatRoute(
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
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await model.load()
        }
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
            .disabled(model.state.isStarting)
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
                    Text("open")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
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
        if model.state.needsCloseConfirm {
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
            let title = model.state.chats.first(where: { $0.sessionId == id })?.label
                ?? "Conductor"
            openedRoute = ConductorChatRoute(id: id, title: title)
        }
    }
}
