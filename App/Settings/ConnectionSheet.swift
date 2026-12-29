import SwiftUI
import ConductorCore

/// The Change Server sheet: the server address and token form. It closes once the server verifies.
struct ConnectionSheet: View {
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

    private var isVerifying: Bool {
        status == .verifying
    }

    private var trimmedServerText: String {
        serverText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var tokenPlaceholder: String {
        appSession.hasStoredToken ? "Saved" : "Bearer token"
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
                            Text("Verify & Save")
                                .foregroundStyle(Theme.primaryForeground)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.primary)
                        .disabled(trimmedServerText.isEmpty || isVerifying)
                        if isVerifying {
                            ProgressView()
                        }
                    }
                    .listRowBackground(Theme.card)

                    switch status {
                    case .idle:
                        EmptyView()
                    case .verifying:
                        Text("Checking server…")
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedForeground)
                            .listRowBackground(Theme.card)
                    case .failure(let message):
                        InlineErrorLine(text: message)
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.popover.ignoresSafeArea())
            .navigationTitle("Change Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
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
                    dismiss()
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
}
