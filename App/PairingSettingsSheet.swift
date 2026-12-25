import SwiftUI
import ConductorCore

struct PairingSettingsSheet: View {
    private enum SheetStatus: Equatable {
        case idle
        case verifying
        case failure(String)
    }

    @EnvironmentObject private var appSession: AppSession
    @Environment(\.dismiss) private var dismiss

    @State private var serverText = ""
    @State private var tokenText = ""
    @State private var status: SheetStatus = .idle
    @State private var pairTask: Task<Void, Never>?
    @State private var confirmingForget = false

    private var isVerifying: Bool {
        status == .verifying
    }

    private var trimmedServerText: String {
        serverText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var tokenPlaceholder: String {
        appSession.hasStoredToken ? "Saved" : "Bearer token"
    }

    private var showsStatusRow: Bool {
        switch status {
        case .idle:
            return false
        case .verifying, .failure:
            return true
        }
    }

    private var failureMessage: String? {
        if case .failure(let message) = status {
            return message
        }
        return nil
    }

    private var chatEngineValue: String {
        guard let summary = appSession.summary else {
            return "—"
        }
        return summary.server.chatEngineName ?? "Not configured"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("https://conductor.example.com", text: $serverText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .disabled(isVerifying)
                        .listRowBackground(Theme.elevated)
                    SecureField(tokenPlaceholder, text: $tokenText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isVerifying)
                        .listRowBackground(Theme.elevated)
                }

                Section {
                    HStack(spacing: 12) {
                        Button {
                            connect()
                        } label: {
                            Text("Connect")
                                .foregroundStyle(Theme.background)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.primary)
                        .disabled(trimmedServerText.isEmpty || isVerifying)
                        if isVerifying {
                            ProgressView()
                        }
                    }
                    .listRowBackground(Theme.card)

                    if showsStatusRow {
                        statusRow
                            .listRowBackground(Theme.card)
                    }
                }

                if appSession.isPaired && !isVerifying {
                    Section("Connection") {
                        if let error = appSession.refreshError {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(Theme.destructive)
                                .listRowBackground(Theme.card)
                        } else if appSession.summary != nil && failureMessage == nil {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Theme.success)
                                    .frame(width: 8, height: 8)
                                Text("Connected")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foreground)
                                Spacer()
                            }
                            .listRowBackground(Theme.card)
                        }
                        infoRow(
                            label: "Server version",
                            value: appSession.summary?.server.daemonVersion ?? "—"
                        )
                        .listRowBackground(Theme.card)
                        infoRow(
                            label: "Chat engine",
                            value: chatEngineValue
                        )
                        .listRowBackground(Theme.card)
                        Button(role: .destructive) {
                            confirmingForget = true
                        } label: {
                            Text("Forget server")
                                .foregroundStyle(Theme.destructive)
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Server Pairing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if serverText.isEmpty, let credentials = appSession.credentials {
                    serverText = credentials.serverURL.origin
                }
            }
            .onDisappear {
                pairTask?.cancel()
            }
            .confirmationDialog(
                "Forget this server?",
                isPresented: $confirmingForget,
                titleVisibility: .visible
            ) {
                Button("Forget server", role: .destructive) {
                    forgetServer()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The stored URL and token will be removed from the Keychain.")
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch status {
        case .idle:
            EmptyView()
        case .verifying:
            Text("Checking server…")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
        case .failure(let message):
            statusMessage(message)
        }
    }

    private func statusMessage(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.destructive)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.elevated)
            )
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(Theme.foreground)
                .multilineTextAlignment(.trailing)
        }
    }

    private func connect() {
        pairTask?.cancel()
        let server = serverText
        let token = tokenText
        status = .verifying
        pairTask = Task { @MainActor in
            do {
                let outcome = try await appSession.pair(serverText: server, token: token)
                guard !Task.isCancelled else {
                    return
                }
                switch outcome {
                case .connected:
                    tokenText = ""
                    status = .idle
                case .tokenRejected:
                    status = .failure(AppSession.message(for: ConductorAPIError.unauthorized))
                }
            } catch is CancellationError {
                guard !Task.isCancelled else {
                    return
                }
                status = .idle
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                status = .failure(AppSession.message(for: error))
            }
        }
    }

    private func forgetServer() {
        do {
            try appSession.forgetServer()
            tokenText = ""
            status = .idle
        } catch {
            status = .failure("Could not remove the stored credentials. \(error.localizedDescription)")
        }
    }
}
