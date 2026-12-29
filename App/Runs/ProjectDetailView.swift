import SwiftUI
import ConductorCore

@MainActor
struct ProjectDetailView: View {
    @ObservedObject var model: ProjectsModel
    @EnvironmentObject private var session: AppSession
    let project: TrackerItem

    @State private var closedExpanded = false
    @State private var openedEpicRoute: EpicChatRoute?

    private var epicList: ProjectsCore.EpicList? {
        model.epics[project.id]
    }

    private var epicError: String? {
        model.epicErrors[project.id]
    }

    private var supportsEpicChat: Bool {
        project.tracker != "plane"
    }

    private var epicOverviews: [String: EpicOverview] {
        model.epicOverviews[project.id] ?? [:]
    }

    var body: some View {
        List {
            if let error = epicError {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let list = epicList {
                if list.open.isEmpty && list.closed.isEmpty && epicError == nil {
                    emptyStateRow
                }
                if !list.open.isEmpty {
                    Section {
                        ForEach(list.open) { epic in
                            if supportsEpicChat {
                                openEpicRow(epic)
                            } else {
                                epicRow(epic)
                            }
                        }
                    } header: {
                        if supportsEpicChat {
                            SectionHeaderLabel(title: "Epics · tap to open Autopilot Chat")
                        } else {
                            sectionHeader("Epics")
                        }
                    }
                }
                if !list.closed.isEmpty {
                    Section {
                        if closedExpanded {
                            ForEach(list.closed) { epic in
                                epicRow(epic)
                            }
                        }
                    } header: {
                        closedHeader(count: list.closed.count)
                    }
                }
            } else if epicError == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(project.title ?? project.key ?? "Project")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await model.loadEpics(projectID: project.id)
            if supportsEpicChat {
                await model.loadEpicOverviews(projectID: project.id)
            }
        }
        .task(id: project.id) {
            if model.epics[project.id] == nil {
                await model.loadEpics(projectID: project.id)
                if supportsEpicChat {
                    await model.loadEpicOverviews(projectID: project.id)
                }
            }
        }
        .navigationDestination(item: $openedEpicRoute) { route in
            if let credentials = session.credentials {
                EpicChatView(
                    route: route,
                    credentials: credentials,
                    transport: session.transport
                )
            }
        }
    }

    private var emptyStateRow: some View {
        ContentUnavailableView {
            Label("No epics", systemImage: "list.bullet")
        } description: {
            Text("Pull to refresh.")
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote)
            .foregroundStyle(Theme.mutedForeground)
    }

    private func closedHeader(count: Int) -> some View {
        Button {
            closedExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("Closed (\(count))")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                Image(systemName: closedExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Theme.mutedForeground)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openEpicRow(_ epic: TrackerItem) -> some View {
        let overview = epicOverviews[epic.id]
        let mode = overview?.epicMode ?? epic.epicMode
        let secondLine: String
        if let overview {
            secondLine = EpicChatText.projectLine(
                status: overview.status,
                running: overview.running,
                done: overview.done,
                counted: overview.counted
            )
        } else {
            secondLine = epic.status.rawValue
        }
        let key = epic.key ?? overview?.key ?? ""
        let title = epic.title ?? overview?.title ?? ""
        return Button {
            openedEpicRoute = EpicChatRoute(
                id: epic.id,
                key: key,
                title: title,
                mode: mode ?? .paused
            )
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    if !key.isEmpty {
                        Text(key)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(
                                mode == .autopilot ? Theme.primary : Theme.mutedForeground
                            )
                            .lineLimit(1)
                    }
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if let mode {
                        modePill(mode)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(Theme.mutedForeground)
                }
                Text(secondLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func modePill(_ mode: EpicMode) -> SourceBadge {
        switch mode {
        case .autopilot:
            return SourceBadge(text: "autopilot", style: .primary)
        case .standard:
            return SourceBadge(text: "standard", style: .success)
        case .paused:
            return SourceBadge(text: "paused", style: .neutral)
        }
    }

    private func epicRow(_ epic: TrackerItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let key = epic.key, !key.isEmpty {
                Text(key)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
            Text(epic.title ?? "")
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .lineLimit(2)
            Spacer(minLength: 8)
            statusCapsule(epic.status)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func statusCapsule(_ status: TrackerItemStatus) -> some View {
        Text(status.rawValue)
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(statusColor(status))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Theme.card)
            )
    }

    private func statusColor(_ status: TrackerItemStatus) -> Color {
        switch status {
        case .waitingOnYou, .yourHands, .blocked:
            return Theme.needsYou
        case .running, .inProgress:
            return Theme.success
        default:
            return Theme.mutedForeground
        }
    }
}
