import Foundation
import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct SessionInboxView: View {
    @StateObject private var model: SessionInboxModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingNewSession = false
    @State private var pendingStop: InboxSession?
    @State private var activeRoute: TerminalRoute?
    private let store: CredentialStore
    private let transport: HTTPTransport

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.store = store
        self.transport = transport
        _model = StateObject(
            wrappedValue: SessionInboxModel(store: store, transport: transport)
        )
    }

    var body: some View {
        Group {
            if !model.hasLoaded && model.sessions.isEmpty && model.error == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                listContent
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingNewSession = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New Session")
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                return
            }
            await model.poll()
            while !Task.isCancelled {
                try? await Task<Never, Never>.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else {
                    return
                }
                await model.poll()
            }
        }
        .sheet(isPresented: $showingNewSession) {
            NewSessionSheet(model: model) { record in
                open(record: record)
            }
        }
        .navigationDestination(item: $activeRoute) { route in
            TerminalScreen(
                route: route,
                store: store,
                transport: transport
            ) { message in
                model.reportStopError(message)
            }
        }
        .alert(
            "Stop \(pendingStop?.label ?? "")?",
            isPresented: Binding(
                get: { pendingStop != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingStop = nil
                    }
                }
            ),
            presenting: pendingStop
        ) { session in
            Button("Stop", role: .destructive) {
                pendingStop = nil
                if case .conductor(let record) = session.source {
                    Task { await model.stop(id: record.id) }
                }
            }
            Button("Cancel", role: .cancel) {
                pendingStop = nil
            }
        } message: { _ in
            Text("The tmux session ends. This cannot be undone.")
        }
    }

    private var listContent: some View {
        List {
            if let error = model.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let stopError = model.stopError {
                InlineErrorLine(text: stopError)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if model.sessions.isEmpty {
                if model.hasLoaded {
                    emptyStateRow
                }
            } else {
                ForEach(model.sessions) { session in
                    sessionRow(session)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            model.dismissStopError()
            await model.load()
        }
    }

    private var emptyStateRow: some View {
        VStack(spacing: 12) {
            Text("No sessions")
                .font(.headline)
                .foregroundStyle(Theme.mutedForeground)
            Button {
                showingNewSession = true
            } label: {
                Text("New Session")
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

    private func sessionRow(_ session: InboxSession) -> some View {
        Button {
            open(session: session)
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                SessionInboxRow(session: session, now: context.date)
            }
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canStop(session) {
                Button(role: .destructive) {
                    pendingStop = session
                } label: {
                    Text("Stop")
                }
            }
        }
    }

    private func canStop(_ session: InboxSession) -> Bool {
        guard case .conductor(let record) = session.source else {
            return false
        }
        return record.status == .running
    }

    private func open(session: InboxSession) {
        guard !session.isExited else {
            return
        }
        activeRoute = TerminalRoute(
            target: session.target,
            title: session.label,
            initialMode: session.initialMode,
            isConductor: isConductor(session)
        )
    }

    private func open(record: TerminalRecord) {
        activeRoute = TerminalRoute(
            target: .conductor(id: record.id),
            title: record.label ?? record.tmuxSession,
            initialMode: .fit,
            isConductor: true
        )
        Task { @MainActor in
            await model.load()
        }
    }

    private func isConductor(_ session: InboxSession) -> Bool {
        if case .conductor = session.source {
            return true
        }
        return false
    }
}

private struct SessionInboxRow: View {
    let session: InboxSession
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 7, height: 7)
                Text(session.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(stateText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(stateColor)
                    .lineLimit(1)
            }
            Text(metadataText)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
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

    private var stateColor: Color {
        switch session.agentState {
        case .needsYou:
            return session.isExited ? Theme.mutedForeground : Theme.needsYou
        case .working:
            return session.isExited ? Theme.mutedForeground : Theme.success
        case .idle, .shell, .unknown:
            return Theme.mutedForeground
        }
    }

    private var stateText: String {
        switch session.source {
        case .conductor(let record):
            if record.status == .exited {
                if let exitStatus = record.exitStatus {
                    return "exited \(exitStatus)"
                }
                return "exited"
            }
            return agentStateText(
                record.agentState,
                reason: record.attentionReason,
                activityAt: record.lastActivityAt ?? record.createdAt
            )
        case .external(let terminal):
            return agentStateText(
                terminal.agentState,
                reason: terminal.attentionReason,
                activityAt: terminal.lastActivityAt ?? terminal.createdAt
            )
        }
    }

    private func agentStateText(
        _ agentState: AgentState,
        reason: AttentionReason?,
        activityAt: Date
    ) -> String {
        switch agentState {
        case .needsYou:
            return needsYouText(reason)
        case .working:
            return "working · \(AgeFormatter.text(from: activityAt, now: now))"
        case .idle:
            return "idle · \(AgeFormatter.text(from: activityAt, now: now))"
        case .shell:
            return "shell"
        case .unknown:
            return "unknown"
        }
    }

    private func needsYouText(_ reason: AttentionReason?) -> String {
        switch reason {
        case .permission:
            return "needs you · permission"
        case .question:
            return "needs you · question"
        case .yesNo:
            return "needs you · y/n"
        case .turnFinished:
            return "needs you · reply"
        case .unrecognized(let raw):
            return raw.isEmpty ? "needs you" : "needs you · \(raw)"
        case nil:
            return "needs you"
        }
    }

    private var metadataText: String {
        var parts: [String]
        switch session.source {
        case .conductor(let record):
            parts = [record.preset.rawValue]
            let folder = URL(fileURLWithPath: record.cwd).lastPathComponent
            if !folder.isEmpty {
                parts.append(folder)
            }
        case .external(let terminal):
            parts = ["external"]
            parts.append(
                terminal.windows == 1 ? "1 window" : "\(terminal.windows) windows"
            )
        }
        if session.attachedClients > 0 {
            parts.append("\(session.attachedClients) attached")
        }
        return parts.joined(separator: " · ")
    }
}
