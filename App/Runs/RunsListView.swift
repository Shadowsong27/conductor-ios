import Foundation
import SwiftUI
import ConductorCore

@MainActor
struct RunsListView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @ObservedObject var model: RunsModel

    @State private var poller: ForegroundPoller?
    @State private var isVisible = false
    @State private var healthExpanded = false
    @State private var pendingAction: PendingAction?

    private struct PendingAction: Identifiable {
        enum Kind {
            case stop
            case handOver
        }

        let kind: Kind
        let identifier: String

        var id: String {
            "\(identifier)-\(kind == .stop ? "stop" : "handOver")"
        }

        var title: String {
            switch kind {
            case .stop:
                return "Stop \(identifier)?"
            case .handOver:
                return "Hand over \(identifier)?"
            }
        }

        var confirmTitle: String {
            switch kind {
            case .stop:
                return "Stop"
            case .handOver:
                return "Hand over"
            }
        }

        var message: String {
            switch kind {
            case .stop:
                return "The item is held in the Inbox and the same run resumes when the hold clears."
            case .handOver:
                return "This attempt ends and starts again on another host."
            }
        }
    }

    var body: some View {
        contentWithLifecycle
            .confirmationDialog(
                pendingAction?.title ?? "",
                isPresented: isConfirmingAction,
                titleVisibility: .visible,
                presenting: pendingAction
            ) { action in
                dialogActions(for: action)
            } message: { action in
                dialogMessage(for: action)
            }
    }

    @ViewBuilder
    private var contentArea: some View {
        if !model.hasLoaded && model.error == nil {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            listContent
        }
    }

    private var contentWithLifecycle: some View {
        contentArea
            .background(Theme.background.ignoresSafeArea())
            .onAppear {
                isVisible = true
                ensurePoller()
                poller?.setActive(scenePhase == .active)
                poller?.setVisible(true)
            }
            .onDisappear {
                isVisible = false
                poller?.setVisible(false)
            }
            .onChange(of: scenePhase) { _, newPhase in
                poller?.setActive(newPhase == .active)
            }
            .onChange(of: session.refreshInterval) { _, _ in
                guard isVisible else {
                    return
                }
                poller?.setVisible(false)
                poller?.setVisible(true)
            }
            .onChange(of: session.runsWindow) { _, _ in
                reloadAfterChange()
            }
            .onChange(of: model.credentialsRevision) { _, _ in
                reloadAfterChange()
            }
    }

    private var isConfirmingAction: Binding<Bool> {
        Binding(
            get: { pendingAction != nil },
            set: { isPresented in
                if !isPresented {
                    pendingAction = nil
                }
            }
        )
    }

    @ViewBuilder
    private func dialogActions(for action: PendingAction) -> some View {
        let role: ButtonRole? = action.kind == .stop ? .destructive : nil
        Button(action.confirmTitle, role: role) {
            pendingAction = nil
            perform(action)
        }
        Button("Cancel", role: .cancel) {
            pendingAction = nil
        }
    }

    @ViewBuilder
    private func dialogMessage(for action: PendingAction) -> some View {
        Text(action.message)
    }

    private var listContent: some View {
        List {
            if model.paused {
                pausedBanner
            }
            if let message = model.actionMessage {
                resultLine(message)
            }
            if let error = model.error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            serviceHealthRow
            runSection("Needs you", model.needsYou)
            runSection("Running", model.running)
            runSection("Recent", model.recent)
            if model.hasLoaded && allEmpty && model.error == nil {
                emptyStateRow
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await model.reload()
        }
    }

    private var allEmpty: Bool {
        model.needsYou.isEmpty && model.running.isEmpty && model.recent.isEmpty
    }

    private var pausedBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Dispatch paused")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foreground)
            if let reason = model.pausedReason, !reason.isEmpty {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.needsYou, lineWidth: 1)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func resultLine(_ message: String) -> some View {
        if model.actionIsError {
            InlineErrorLine(text: message)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    private var serviceHealthRow: some View {
        let summary = Self.serviceHealthSummary(
            model.serviceHealth,
            loaded: model.serviceHealthLoaded
        )
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                healthExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(summary.text)
                        .font(.footnote)
                        .foregroundStyle(summary.color)
                    Spacer(minLength: 8)
                    if !model.serviceHealth.isEmpty {
                        Image(systemName: healthExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.serviceHealth.isEmpty)
            if healthExpanded {
                ForEach(model.serviceHealth) { entry in
                    Text(Self.serviceHealthDetail(entry))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Self.serviceHealthColor(entry.status))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote)
            .foregroundStyle(Theme.mutedForeground)
    }

    @ViewBuilder
    private func runSection(_ title: String, _ runs: [RunRow]) -> some View {
        if !runs.isEmpty {
            Section {
                ForEach(runs) { run in
                    runRow(run)
                }
            } header: {
                sectionHeader(title)
            }
        }
    }

    private func runRow(_ run: RunRow) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            RunRowView(run: run, now: context.date)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let url = Self.openableURL(run) {
                openURL(url)
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if run.running {
                Button(role: .destructive) {
                    pendingAction = PendingAction(kind: .stop, identifier: run.issueIdentifier)
                } label: {
                    Text("Stop")
                }
                Button {
                    pendingAction = PendingAction(kind: .handOver, identifier: run.issueIdentifier)
                } label: {
                    Text("Hand over")
                }
            }
        }
        .contextMenu {
            if run.running {
                Button(role: .destructive) {
                    pendingAction = PendingAction(kind: .stop, identifier: run.issueIdentifier)
                } label: {
                    Label("Stop", systemImage: "stop.circle")
                }
                Button {
                    pendingAction = PendingAction(kind: .handOver, identifier: run.issueIdentifier)
                } label: {
                    Label("Hand over", systemImage: "arrow.left.arrow.right")
                }
            }
        }
    }

    private var emptyStateRow: some View {
        ContentUnavailableView {
            Label(Self.emptyTitle(for: session.runsWindow), systemImage: "play.circle")
        } description: {
            Text("Pull to refresh.")
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func reloadAfterChange() {
        guard isVisible else {
            return
        }
        Task { @MainActor in
            await model.reload()
        }
    }

    private func ensurePoller() {
        guard poller == nil else {
            return
        }
        let model = self.model
        let session = self.session
        let poller = ForegroundPoller(
            clock: SystemPollClock(),
            interval: { [weak session] in
                session?.refreshInterval.seconds ?? 30
            },
            isLowPower: { ProcessInfo.processInfo.isLowPowerModeEnabled },
            action: { await model.reload() }
        )
        self.poller = poller
    }

    private func perform(_ action: PendingAction) {
        let model = self.model
        Task { @MainActor in
            switch action.kind {
            case .stop:
                await model.stop(identifier: action.identifier)
            case .handOver:
                await model.handOver(identifier: action.identifier)
            }
        }
    }

    private static func openableURL(_ run: RunRow) -> URL? {
        guard let text = run.prURL,
              let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return nil
        }
        return url
    }

    private static func emptyTitle(for window: RunsWindow) -> String {
        switch window {
        case .day:
            return "No runs in the last 24 hours"
        case .week:
            return "No runs in the last 7 days"
        }
    }

    private static func serviceLabel(_ entry: ServiceHealthEntry) -> String {
        if let label = entry.label, !label.isEmpty {
            return label
        }
        return entry.id
    }

    private static func serviceHealthSummary(
        _ entries: [ServiceHealthEntry],
        loaded: Bool
    ) -> (text: String, color: Color) {
        guard loaded else {
            return ("Service health unknown", Theme.mutedForeground)
        }
        if let offline = entries.first(where: { $0.status == .offline }) {
            return ("\(serviceLabel(offline)) offline", Theme.destructive)
        }
        if let degraded = entries.first(where: { $0.status == .degraded }) {
            return ("\(serviceLabel(degraded)) degraded", Theme.needsYou)
        }
        return ("All services OK", Theme.mutedForeground)
    }

    private static func serviceHealthDetail(_ entry: ServiceHealthEntry) -> String {
        var parts = [serviceLabel(entry), entry.status.rawValue]
        if let reason = entry.reason, !reason.isEmpty {
            parts.append(reason)
        }
        return parts.joined(separator: " · ")
    }

    private static func serviceHealthColor(_ status: ServiceHealthStatus) -> Color {
        switch status {
        case .degraded:
            return Theme.needsYou
        case .offline:
            return Theme.destructive
        case .ok, .unconfigured, .unknown:
            return Theme.mutedForeground
        }
    }
}
