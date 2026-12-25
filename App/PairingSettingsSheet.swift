import SwiftUI
import ConductorCore

struct PairingSettingsSheet: View {
    private enum SheetStatus: Equatable {
        case idle
        case verifying
        case connected
        case tokenRejected
        case unreachable
        case notConductor
        case invalidURL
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
        case .idle, .connected:
            return false
        case .verifying, .tokenRejected, .unreachable, .notConductor, .invalidURL, .failure:
            return true
        }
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
                        .listRowBackground(Theme.card)
                    SecureField(tokenPlaceholder, text: $tokenText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isVerifying)
                        .listRowBackground(Theme.card)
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

                if status == .connected, appSession.isPaired {
                    Section("Connection") {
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
                        infoRow(
                            label: "Server version",
                            value: appSession.summary?.server.daemonVersion ?? "—"
                        )
                        .listRowBackground(Theme.card)
                        infoRow(
                            label: "Chat engine",
                            value: appSession.summary?.server.chatEngineName ?? "Not configured"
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
                if appSession.isPaired, status == .idle {
                    status = .connected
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
        case .idle, .connected:
            EmptyView()
        case .verifying:
            Text("Checking server…")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
        case .tokenRejected:
            statusMessage("Token rejected. Check the token. After several failures the server blocks attempts for a while.")
        case .unreachable:
            statusMessage("Cannot reach this server. Check the address and your connection.")
        case .notConductor:
            statusMessage("This address did not answer like a Conductor server.")
        case .invalidURL:
            statusMessage("Enter an https:// address.")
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
                    status = .connected
                case .tokenRejected:
                    status = .tokenRejected
                }
            } catch is CancellationError {
                guard !Task.isCancelled else {
                    return
                }
                status = .idle
            } catch let error as ServerURLError {
                guard !Task.isCancelled else {
                    return
                }
                switch error {
                case .invalidURL:
                    status = .invalidURL
                }
            } catch let error as ConductorAPIError {
                guard !Task.isCancelled else {
                    return
                }
                status = mapStatus(for: error)
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                status = .failure(error.localizedDescription)
            }
        }
    }

    private func mapStatus(for error: ConductorAPIError) -> SheetStatus {
        switch error {
        case .unauthorized:
            return .tokenRejected
        case .rateLimited(let retryAfter):
            if let retryAfter {
                let seconds = max(1, Int(retryAfter.rounded(.up)))
                return .failure("The server is rate limiting attempts. Try again in \(seconds) seconds.")
            }
            return .failure("The server is rate limiting attempts. Try again shortly.")
        case .server(let statusCode, let code, let message):
            let detail = message ?? code
            if let detail, !detail.isEmpty {
                return .failure("Server error \(statusCode): \(detail).")
            }
            return .failure("Server error \(statusCode).")
        case .unexpectedResponse, .decoding:
            return .notConductor
        case .transport:
            return .unreachable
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
