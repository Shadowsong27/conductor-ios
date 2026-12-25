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

                    if showsStatusRow {
                        statusRow
                            .listRowBackground(Theme.card)
                    }
                }

                if appSession.isPaired && !isVerifying {
                    Section("Connection") {
                        if let error = appSession.refreshError {
                            InlineErrorLine(text: error)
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
                        MetricRow(
                            label: "Server version",
                            value: appSession.summary?.server.daemonVersion ?? "—",
                            labelColor: Theme.mutedForeground,
                            style: .plain
                        )
                        .listRowBackground(Theme.card)
                        MetricRow(
                            label: "Chat engine",
                            value: chatEngineText(appSession.summary),
                            valueColor: chatEngineColor(appSession.summary),
                            labelColor: Theme.mutedForeground,
                            style: .plain
                        )
                        .listRowBackground(Theme.card)
                        Button(role: .destructive) {
                            confirmingForget = true
                        } label: {
                            Text("Forget server")
                                .foregroundStyle(Theme.destructive)
                                .frame(minHeight: 44)
                        }
                        .listRowBackground(Theme.card)
                    }

                    Section("Capabilities") {
                        MetricRow(
                            label: "Auth required",
                            value: authRequiredText,
                            labelColor: Theme.mutedForeground,
                            style: .plain
                        )
                        .listRowBackground(Theme.card)
                        capabilityRow(
                            label: "Terminal observe",
                            supported: appSession.summary?.capabilities.terminalObserve
                        )
                        capabilityRow(
                            label: "Ready frame",
                            supported: appSession.summary?.capabilities.terminalReadyFrame
                        )
                        capabilityRow(
                            label: "Agent state",
                            supported: appSession.summary?.capabilities.terminalAgentState
                        )
                    }

                    Section("Notifications") {
                        PushTestRow(model: appSession.pushTestModel)
                            .listRowBackground(Theme.card)
                    }

                    Section("Preferences") {
                        Picker("Auto-refresh", selection: $appSession.refreshInterval) {
                            ForEach(RefreshInterval.allCases, id: \.self) { interval in
                                Text(intervalLabel(interval)).tag(interval)
                            }
                        }
                        .listRowBackground(Theme.card)
                        Picker("Runs window", selection: $appSession.runsWindow) {
                            ForEach(RunsWindow.allCases, id: \.self) { window in
                                Text(windowLabel(window)).tag(window)
                            }
                        }
                        .listRowBackground(Theme.card)
                        Text("Polling pauses in the background and slows in Low Power Mode.")
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedForeground)
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Settings")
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

    private var authRequiredText: String {
        guard let authRequired = appSession.summary?.server.authRequired else {
            return "—"
        }
        return authRequired ? "Yes" : "No"
    }

    private func capabilityRow(label: String, supported: Bool?) -> some View {
        let value: String
        let valueColor: Color
        switch supported {
        case .some(true):
            value = "Supported"
            valueColor = Theme.success
        case .some(false):
            value = "Not supported"
            valueColor = Theme.mutedForeground
        case .none:
            value = "—"
            valueColor = Theme.mutedForeground
        }
        return MetricRow(
            label: label,
            value: value,
            valueColor: valueColor,
            labelColor: Theme.mutedForeground,
            style: .plain
        )
        .listRowBackground(Theme.card)
    }

    private func intervalLabel(_ interval: RefreshInterval) -> String {
        switch interval {
        case .off:
            return "Off"
        case .fifteen:
            return "15 s"
        case .thirty:
            return "30 s"
        case .sixty:
            return "60 s"
        }
    }

    private func windowLabel(_ window: RunsWindow) -> String {
        switch window {
        case .day:
            return "24 hours"
        case .week:
            return "7 days"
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
        InlineErrorLine(text: text)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.elevated)
            )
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

@MainActor
private struct PushTestRow: View {
    @ObservedObject var model: PushTestModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    Task { @MainActor in
                        await model.send()
                    }
                } label: {
                    Text("Test Push Alert")
                        .foregroundStyle(Theme.background)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .disabled(model.pushTest.isSending)
                if model.pushTest.isSending {
                    ProgressView()
                }
            }
            if let message = model.pushTest.message {
                if model.pushTest.isError {
                    InlineErrorLine(text: message)
                } else {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
