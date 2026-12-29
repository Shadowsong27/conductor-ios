import SwiftUI
import ConductorCore

/// The two sides of the Code tab.
enum CodingSide: Hashable, CaseIterable {
    case chats
    case terminals

    var title: String {
        switch self {
        case .chats: "Chats"
        case .terminals: "Terminals"
        }
    }
}

private struct PollKey: Hashable {
    let side: CodingSide
    let active: Bool
    let interval: RefreshInterval
}

/// Code holds Chats and Terminals behind a switcher. Terminals works on every server,
/// so only the Chats side waits for the server to report Coding Chat.
@MainActor
struct CodingTabView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @State private var side: CodingSide = .chats
    @StateObject private var inboxModel: SessionInboxModel
    private let credentials: ServerCredentials
    private let store: CredentialStore
    private let transport: HTTPTransport

    init(
        credentials: ServerCredentials,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.credentials = credentials
        self.store = store
        self.transport = transport
        _inboxModel = StateObject(
            wrappedValue: SessionInboxModel(store: store, transport: transport)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            SegmentedSwitcher(
                options: CodingSide.allCases,
                selection: $side,
                title: { $0.title },
                count: { option in
                    switch option {
                    case .chats:
                        return session.codingChatsModel.state.chats
                            .filter { $0.status != .closed }
                            .count
                    case .terminals:
                        return inboxModel.sessions.count
                    }
                }
            )
            .background(Theme.sidebar)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 1)
                }

            switch side {
            case .chats:
                chatsContent
            case .terminals:
                SessionInboxView(model: inboxModel, store: store, transport: transport)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .task(id: PollKey(side: side, active: scenePhase == .active, interval: session.refreshInterval)) {
            // Terminals polls itself. On Chats, keep the switcher count alive,
            // only while the app is active; a return to active refreshes at once.
            guard side == .chats, scenePhase == .active else {
                return
            }
            await inboxModel.poll()
            // Auto-refresh Off means one fetch on arrival and no repeats.
            guard session.refreshInterval != .off else {
                return
            }
            while !Task.isCancelled {
                // The Settings interval applies; Low Power Mode polls half as often.
                let base = UInt64(session.refreshInterval.rawValue)
                let seconds = ProcessInfo.processInfo.isLowPowerModeEnabled ? base * 2 : base
                try? await Task<Never, Never>.sleep(nanoseconds: seconds * 1_000_000_000)
                guard !Task.isCancelled else {
                    return
                }
                await inboxModel.poll()
            }
        }
    }

    @ViewBuilder
    private var chatsContent: some View {
        if let summary = session.summary {
            if summary.capabilities.codingChats {
                CodingChatsView(
                    credentials: credentials,
                    model: session.codingChatsModel,
                    store: store,
                    transport: transport
                )
            } else {
                absentView
            }
        } else if let error = session.refreshError {
            errorView(error)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var absentView: some View {
        ContentUnavailableView {
            Label(
                "Coding Chat is not on this server yet",
                systemImage: "chevron.left.forwardslash.chevron.right"
            )
        } actions: {
            Button {
                side = .terminals
            } label: {
                Text("Open Terminals")
                    .foregroundStyle(Theme.primaryForeground)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ error: String) -> some View {
        VStack(spacing: 12) {
            InlineErrorLine(text: error, alignment: .center)
                .multilineTextAlignment(.center)
            Button("Try again") {
                Task { @MainActor in
                    await session.refreshSummary()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.primary)
            .disabled(session.isRefreshing)
            .frame(minHeight: 44)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
