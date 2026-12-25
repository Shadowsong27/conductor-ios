import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct ChatThreadView: View {
    @StateObject private var model: ChatThreadModel
    @Environment(\.scenePhase) private var scenePhase
    private let title: String

    init(
        source: ChatThreadCore.Source,
        credentials: ServerCredentials,
        title: String = "Chat"
    ) {
        _model = StateObject(
            wrappedValue: ChatThreadModel(source: source, credentials: credentials)
        )
        self.title = title
    }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            composer
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.state.turnInProgress && !model.state.isReadOnly {
                    Button("Stop") {
                        Task { await model.stop() }
                    }
                    .disabled(model.state.isSending)
                }
            }
        }
        .task {
            await model.activate()
        }
        .onDisappear {
            Task { @MainActor in
                model.deactivate()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { @MainActor in
                    await model.wake()
                }
            } else {
                Task { @MainActor in
                    model.deactivate()
                }
            }
        }
    }

    @State private var isAtBottom = true

    private var scrollTrigger: String {
        "\(model.state.messages.count)-\(model.state.queuedMessages.count)-\(model.state.pendingText ?? "")-\(model.state.turnInProgress)"
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.state.messages.indices, id: \.self) { index in
                        messageRow(model.state.messages[index])
                    }
                    if let pending = model.state.pendingText {
                        HStack(spacing: 0) {
                            Spacer(minLength: 48)
                            Text(pending)
                                .font(.body)
                                .foregroundStyle(Theme.foreground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                                        .fill(Theme.elevated)
                                )
                                .opacity(0.6)
                        }
                    }
                    if model.state.turnInProgress && !model.state.isReadOnly {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Conductor is working…")
                                .font(.footnote)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    ForEach(model.state.queuedMessages, id: \.id) { queued in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Queued")
                                .font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                            Text(queued.text)
                                .font(.subheadline)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("chat-bottom")
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onAppear {
                proxy.scrollTo("chat-bottom", anchor: .bottom)
            }
            .onChange(of: scrollTrigger) { _, _ in
                // Follow new content only when the reader was already at the bottom,
                // or just sent a message; never pull a reader away from history.
                guard isAtBottom || model.state.pendingText != nil else {
                    return
                }
                withAnimation {
                    proxy.scrollTo("chat-bottom", anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private func messageRow(_ message: ConductorMessage) -> some View {
        if message.isUser {
            HStack(spacing: 0) {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                            .fill(Theme.elevated)
                    )
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if !message.text.isEmpty {
                    MessageText(text: message.text)
                }
                if message.toolCount > 0 {
                    Text("\(message.toolCount) tools used")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var canTapSend: Bool {
        model.state.canSend
            && !model.state.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let error = model.state.error {
                InlineErrorLine(text: error)
            }
            if model.state.isReadOnly {
                VStack(spacing: 8) {
                    Text("This chat is closed.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                    if model.state.canContinue {
                        Button("Continue chat") {
                            Task { await model.continueChat() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.primary)
                        .disabled(model.state.isSending)
                        .frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(
                        "Message",
                        text: Binding(
                            get: { model.state.composerText },
                            set: { model.setComposerText($0) }
                        ),
                        axis: .vertical
                    )
                    .font(.system(size: 16))
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .fill(Theme.elevated)
                    )
                    .disabled(model.state.isDecisionAnswered)
                    Button {
                        Task { await model.send() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(canTapSend ? Theme.primary : Theme.mutedForeground)
                            .frame(width: 44, height: 44)
                    }
                    .disabled(!canTapSend)
                    .accessibilityLabel("Send")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }
}
