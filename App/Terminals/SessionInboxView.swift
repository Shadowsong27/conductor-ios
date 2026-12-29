import Foundation
import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct SessionInboxView: View {
    @ObservedObject private var model: SessionInboxModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingNewSession = false
    @State private var pendingStop: InboxSession?
    @State private var activeRoute: TerminalRoute?
    @State private var discoveredFilter: ExternalFilter = .all
    @State private var expansionOverrides: [String: Bool] = [:]
    private let store: CredentialStore
    private let transport: HTTPTransport

    init(
        model: SessionInboxModel,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.model = model
        self.store = store
        self.transport = transport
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
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { @MainActor in
                        model.dismissStopError()
                        await model.load()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Refresh sessions")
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

    private var conductorSessions: [InboxSession] {
        model.sessions.filter { session in
            if case .conductor = session.source {
                return true
            }
            return false
        }
    }

    private var discoveredSessions: [InboxSession] {
        model.sessions.filter { session in
            if case .external = session.source {
                return true
            }
            return false
        }
    }

    private var orderedDiscovered: [InboxSession] {
        DiscoveredSessions.ordered(discoveredSessions)
    }

    private var filteredDiscovered: [InboxSession] {
        DiscoveredSessions.filter(orderedDiscovered, discoveredFilter)
    }

    private var discoveredCounts: ExternalFilterCounts {
        DiscoveredSessions.counts(discoveredSessions)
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
            conductorHeaderRow
            if conductorSessions.isEmpty {
                conductorEmptyRow
            } else {
                ForEach(conductorSessions) { session in
                    conductorListRow(
                        session,
                        isFirst: conductorSessions.first?.id == session.id,
                        isLast: conductorSessions.last?.id == session.id
                    )
                }
            }
            if !discoveredSessions.isEmpty {
                discoveredHeaderRow
                if filteredDiscovered.isEmpty {
                    discoveredEmptyRow
                } else {
                    ForEach(filteredDiscovered) { session in
                        discoveredListRow(
                            session,
                            isFirst: filteredDiscovered.first?.id == session.id,
                            isLast: filteredDiscovered.last?.id == session.id
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            model.dismissStopError()
            await model.load()
        }
    }

    private var conductorHeaderRow: some View {
        Text("CONDUCTOR")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .padding(.leading, 18)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var discoveredHeaderRow: some View {
        HStack(spacing: 6) {
            Text("DISCOVERED ON HOST")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 4)
            ForEach(ExternalFilter.allCases, id: \.rawValue) { filter in
                FilterPill(
                    title: filterTitle(filter),
                    count: discoveredCounts[filter],
                    isActive: discoveredFilter == filter
                ) {
                    discoveredFilter = filter
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(minHeight: 44)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var conductorEmptyRow: some View {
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
        .frame(maxWidth: .infinity, minHeight: 140)
        .padding(.vertical, 8)
        .cardSegment(isFirst: true, isLast: true)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var discoveredEmptyRow: some View {
        Text("No \(filterTitle(discoveredFilter)) sessions on this host")
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 12)
            .cardSegment(isFirst: true, isLast: true)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func conductorListRow(
        _ session: InboxSession,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(conductorStateColor(session))
                    .frame(width: 7, height: 7)
                    .frame(width: 13, height: 13)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(session.label)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        if let preset = conductorPreset(session) {
                            SourceBadge(text: preset, style: .neutral)
                        }
                    }
                    Text(conductorMeta(session))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                open(session: session)
            }
            if !session.isExited {
                RowActionButton(title: "Open", isPrimary: false) {
                    open(session: session)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .cardSegment(isFirst: isFirst, isLast: isLast)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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

    private func discoveredListRow(
        _ session: InboxSession,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        VStack(spacing: 0) {
            discoveredMainRow(session)
            if isExpanded(session) {
                workspaceSubList(session)
            }
        }
        .cardSegment(isFirst: isFirst, isLast: isLast)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func discoveredMainRow(_ session: InboxSession) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                discoveredDot(session)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(session.label)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        if case .external(let terminal) = session.source {
                            SourceBadge(source: terminal.source)
                        }
                    }
                    Text(DiscoveredSessions.metaText(session))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                toggleExpansion(session)
            }
            RowActionButton(title: "Attach", isPrimary: isHerdr(session)) {
                openDiscovered(session)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func workspaceSubList(_ session: InboxSession) -> some View {
        if case .external(let terminal) = session.source {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                ForEach(terminal.workspaces, id: \.workspaceId) { workspace in
                    workspaceRow(session: session, workspace: workspace)
                    if workspace.workspaceId != terminal.workspaces.last?.workspaceId {
                        Rectangle()
                            .fill(Theme.border.opacity(0.6))
                            .frame(height: 1)
                    }
                }
            }
            .background(Theme.subListBackground)
        }
    }

    private func workspaceRow(session: InboxSession, workspace: HerdrWorkspace) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                HerdrStatusDot(status: workspace.agentStatus)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspaceTitle(workspace))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Text(DiscoveredSessions.metaText(workspace))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                openDiscovered(session, workspace: workspace)
            }
            RowActionButton(title: "Focus", isPrimary: false, height: 24) {
                openDiscovered(session, workspace: workspace)
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 12)
        .padding(.vertical, 2)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func discoveredDot(_ session: InboxSession) -> some View {
        if case .external(let terminal) = session.source, terminal.source == .herdr {
            HerdrStatusDot(status: DiscoveredSessions.rollupStatus(session))
        } else {
            Circle()
                .fill(tmuxStateColor(session.agentState))
                .frame(width: 7, height: 7)
                .frame(width: 13, height: 13)
        }
    }

    private func filterTitle(_ filter: ExternalFilter) -> String {
        switch filter {
        case .all:
            return "All"
        case .herdr:
            return "herdr"
        case .tmux:
            return "tmux"
        }
    }

    private func isHerdr(_ session: InboxSession) -> Bool {
        guard case .external(let terminal) = session.source else {
            return false
        }
        return terminal.source == .herdr
    }

    private func isExpanded(_ session: InboxSession) -> Bool {
        guard case .external(let terminal) = session.source,
              terminal.source == .herdr,
              !terminal.workspaces.isEmpty
        else {
            return false
        }
        if let override = expansionOverrides[session.id] {
            return override
        }
        return terminal.workspaces.count >= 2
    }

    private func toggleExpansion(_ session: InboxSession) {
        guard case .external(let terminal) = session.source,
              terminal.source == .herdr,
              !terminal.workspaces.isEmpty
        else {
            return
        }
        expansionOverrides[session.id] = !isExpanded(session)
    }

    private func workspaceTitle(_ workspace: HerdrWorkspace) -> String {
        let label = workspace.label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty {
            return label
        }
        if workspace.number > 0 {
            return "workspace \(workspace.number)"
        }
        return workspace.workspaceId
    }

    private func conductorPreset(_ session: InboxSession) -> String? {
        guard case .conductor(let record) = session.source else {
            return nil
        }
        let preset = record.preset.rawValue
        return preset.isEmpty ? nil : preset
    }

    private func conductorStateColor(_ session: InboxSession) -> Color {
        switch session.agentState {
        case .needsYou:
            return session.isExited ? Theme.mutedForeground : Theme.needsYou
        case .working:
            return session.isExited ? Theme.mutedForeground : Theme.success
        case .idle, .shell, .unknown:
            return Theme.mutedForeground
        }
    }

    private func tmuxStateColor(_ agentState: AgentState) -> Color {
        switch agentState {
        case .needsYou:
            return Theme.needsYou
        case .working:
            return Theme.success
        case .idle, .shell, .unknown:
            return Theme.mutedForeground
        }
    }

    private func conductorMeta(_ session: InboxSession) -> String {
        guard case .conductor(let record) = session.source else {
            return ""
        }
        var parts: [String] = []
        let folder = URL(fileURLWithPath: record.cwd).lastPathComponent
        if !folder.isEmpty {
            parts.append(folder)
        }
        parts.append(conductorStateText(record))
        return parts.joined(separator: " · ")
    }

    private func conductorStateText(_ record: TerminalRecord) -> String {
        if record.status == .exited {
            if let exitStatus = record.exitStatus {
                return "exited \(exitStatus)"
            }
            return "exited"
        }
        switch record.agentState {
        case .needsYou:
            return needsYouText(record.attentionReason)
        case .working:
            return "working"
        case .idle:
            return "idle"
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

    private func openDiscovered(_ session: InboxSession, workspace: HerdrWorkspace? = nil) {
        guard case .external(let terminal) = session.source else {
            return
        }
        let target: TerminalTarget
        let title: String
        if terminal.source == .herdr {
            if let workspace {
                target = .external(
                    name: terminal.name,
                    source: .herdr,
                    workspaceId: workspace.workspaceId
                )
                title = "herdr · \(terminal.name)/\(workspaceTitle(workspace))"
            } else {
                target = .external(name: terminal.name, source: .herdr, workspaceId: nil)
                title = "herdr · \(terminal.name)"
            }
        } else {
            target = .external(name: terminal.name, source: terminal.source, workspaceId: nil)
            title = terminal.name
        }
        activeRoute = TerminalRoute(
            target: target,
            title: title,
            initialMode: session.initialMode,
            isConductor: false,
            sourceBadge: terminal.source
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

private struct RowActionButton: View {
    let title: String
    let isPrimary: Bool
    var height: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: height <= 24 ? 11 : 12, weight: .semibold))
                .foregroundStyle(isPrimary ? Theme.primaryForeground : Theme.foreground)
                .padding(.horizontal, 10)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(isPrimary ? Theme.primary : Theme.background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(isPrimary ? Theme.primary : Theme.border, lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct HerdrStatusDot: View {
    let status: HerdrAgentStatus

    var body: some View {
        ZStack {
            switch status {
            case .working:
                Circle()
                    .stroke(Theme.primary.opacity(0.22), lineWidth: 3)
                    .frame(width: 13, height: 13)
                Circle()
                    .fill(Theme.primary)
                    .frame(width: 7, height: 7)
            case .done:
                Circle()
                    .fill(Theme.success)
                    .frame(width: 7, height: 7)
            case .blocked:
                Circle()
                    .fill(Theme.needsYou)
                    .frame(width: 7, height: 7)
            case .idle, .unknown:
                Circle()
                    .fill(Theme.mutedForeground)
                    .opacity(0.55)
                    .frame(width: 7, height: 7)
            }
        }
        .frame(width: 13, height: 13)
    }
}

private struct CardSegmentModifier: ViewModifier {
    let isFirst: Bool
    let isLast: Bool

    func body(content: Content) -> some View {
        let radius = Theme.panelCornerRadius
        return content
            .background(Theme.card)
            .clipShape(CardSegmentClip(isFirst: isFirst, isLast: isLast, radius: radius))
            .overlay(
                CardSegmentBorder(isFirst: isFirst, isLast: isLast, radius: radius)
                    .stroke(Theme.border, lineWidth: 1)
            )
            .overlay(alignment: .bottom) {
                if !isLast {
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 1)
                }
            }
    }
}

private struct CardSegmentClip: Shape {
    let isFirst: Bool
    let isLast: Bool
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? radius : 0,
            bottomLeadingRadius: isLast ? radius : 0,
            bottomTrailingRadius: isLast ? radius : 0,
            topTrailingRadius: isFirst ? radius : 0,
            style: .continuous
        )
        .path(in: rect)
    }
}

private struct CardSegmentBorder: Shape {
    let isFirst: Bool
    let isLast: Bool
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width, rect.height) / 2)
        let inner = rect.insetBy(dx: 0.5, dy: 0.5)
        if isFirst && isLast {
            return UnevenRoundedRectangle(
                topLeadingRadius: r,
                bottomLeadingRadius: r,
                bottomTrailingRadius: r,
                topTrailingRadius: r,
                style: .continuous
            )
            .path(in: inner)
        }
        var path = Path()
        if isFirst {
            path.move(to: CGPoint(x: inner.minX, y: inner.maxY))
            path.addLine(to: CGPoint(x: inner.minX, y: inner.minY + r))
            path.addQuadCurve(
                to: CGPoint(x: inner.minX + r, y: inner.minY),
                control: CGPoint(x: inner.minX, y: inner.minY)
            )
            path.addLine(to: CGPoint(x: inner.maxX - r, y: inner.minY))
            path.addQuadCurve(
                to: CGPoint(x: inner.maxX, y: inner.minY + r),
                control: CGPoint(x: inner.maxX, y: inner.minY)
            )
            path.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
        } else if isLast {
            path.move(to: CGPoint(x: inner.minX, y: inner.minY))
            path.addLine(to: CGPoint(x: inner.minX, y: inner.maxY - r))
            path.addQuadCurve(
                to: CGPoint(x: inner.minX + r, y: inner.maxY),
                control: CGPoint(x: inner.minX, y: inner.maxY)
            )
            path.addLine(to: CGPoint(x: inner.maxX - r, y: inner.maxY))
            path.addQuadCurve(
                to: CGPoint(x: inner.maxX, y: inner.maxY - r),
                control: CGPoint(x: inner.maxX, y: inner.maxY)
            )
            path.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
        } else {
            path.move(to: CGPoint(x: inner.minX, y: inner.minY))
            path.addLine(to: CGPoint(x: inner.minX, y: inner.maxY))
            path.move(to: CGPoint(x: inner.maxX, y: inner.minY))
            path.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
        }
        return path
    }
}

private extension View {
    func cardSegment(isFirst: Bool, isLast: Bool) -> some View {
        modifier(CardSegmentModifier(isFirst: isFirst, isLast: isLast))
    }
}
