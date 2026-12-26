import SwiftUI
import ConductorCore

@MainActor
struct CodingTabView: View {
    @EnvironmentObject private var session: AppSession
    @Binding var selection: AppTab
    private let credentials: ServerCredentials

    init(credentials: ServerCredentials, selection: Binding<AppTab>) {
        self.credentials = credentials
        self._selection = selection
    }

    var body: some View {
        Group {
            if let summary = session.summary {
                if summary.capabilities.codingChats {
                    CodingChatsView(
                        credentials: credentials,
                        model: session.codingChatsModel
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
        .background(Theme.background.ignoresSafeArea())
    }

    private var absentView: some View {
        ContentUnavailableView {
            Label(
                "Coding Chat is not on this server yet",
                systemImage: "chevron.left.forwardslash.chevron.right"
            )
        } actions: {
            Button {
                selection = .terminals
            } label: {
                Text("Open Terminals")
                    .foregroundStyle(Theme.background)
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
