import SwiftUI
import ConductorCore

/// The Runs → Roadmap page (HARN-5398 D1-D3, D9-D10): the project switcher with memory, the mode
/// chips, the epic cards and Unplaced / Intake. Tapping a row opens the Ticket Quick-View. A Plane
/// project has no roadmap, so it keeps its plain epic list.
@MainActor
struct RoadmapView: View {
    @ObservedObject var model: ProjectsModel
    /// Counts for the chips and badges, and the Quick-View sheet (HARN-5398 D3).
    @StateObject private var quickView: QuickViewModel
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    let credentials: ServerCredentials
    let transport: HTTPTransport

    @State private var filter: EpicAttentionFilter = .all
    @State private var expandedFeatures: Set<String> = []
    @State private var expandedDone: Set<String> = []
    @State private var closedExpanded = false
    @State private var openedEpicRoute: EpicChatRoute?
    @State private var showingQuickView = false

    init(
        model: ProjectsModel,
        credentials: ServerCredentials,
        transport: HTTPTransport
    ) {
        self.model = model
        self.credentials = credentials
        self.transport = transport
        _quickView = StateObject(
            wrappedValue: QuickViewModel(
                client: ConductorAPIClient(
                    baseURL: credentials.serverURL,
                    token: credentials.token,
                    transport: transport
                )
            )
        )
    }

    private var selectedProject: TrackerItem? {
        ProjectsCore.selectedProject(in: model.projects, storedID: session.roadmapProjectID)
    }

    private var selectedRoadmap: ProjectsCore.Roadmap? {
        selectedProject.flatMap { model.roadmaps[$0.id] }
    }

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    switcher
                }
                ToolbarItem(placement: .topBarTrailing) {
                    runningBadge
                }
            }
            .task(id: selectedProject?.id) {
                await loadSelected()
            }
            .onChange(of: selectedProject?.id) { _, _ in
                expandedFeatures = []
                expandedDone = []
                closedExpanded = false
            }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhase(phase)
            }
            .onAppear {
                wireAnswerHook()
            }
            .navigationDestination(item: $openedEpicRoute) { route in
                EpicChatView(
                    route: route,
                    credentials: credentials,
                    transport: transport
                )
            }
            .sheet(isPresented: $showingQuickView, onDismiss: { quickView.close() }) {
                QuickViewSheet(
                    model: quickView,
                    inboxKey: "",
                    onOpenDesk: { decisionId in openDesk(decisionId) }
                )
            }
    }

    // MARK: - Loading

    /// Loads the projects when they are not loaded, then the selected project's roadmap (or epics).
    private func loadSelected() async {
        Task { @MainActor in
            await quickView.refresh()
        }
        if !model.hasLoadedProjects {
            await model.reloadProjects()
        }
        guard let project = selectedProject else {
            return
        }
        await loadProject(project)
    }

    private func loadProject(_ project: TrackerItem) async {
        if project.tracker == "plane" {
            await model.loadEpics(projectID: project.id)
        } else {
            await model.loadRoadmap(projectID: project.id)
        }
    }

    /// Pull to refresh: the projects, the selected roadmap and the decision counts.
    private func reload() async {
        Task { @MainActor in
            await quickView.refresh()
        }
        await model.reloadProjects()
        if let project = selectedProject {
            await loadProject(project)
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            Task { @MainActor in
                await quickView.refresh()
            }
        case .background:
            Task { @MainActor in
                await quickView.flush()
            }
        default:
            break
        }
    }

    /// A held answer refreshes the Desk tab's badge (HARN-5397 D6, the Epic Chat rule).
    private func wireAnswerHook() {
        let summary = session
        quickView.afterAnswer = {
            Task { @MainActor in
                await summary.refreshSummary()
            }
        }
    }

    // MARK: - Actions

    private func openTicket(_ ticket: QuickViewTicket) {
        quickView.open(.ticket(ticket))
        showingQuickView = true
    }

    /// "Desk ↗": close the sheet, then show the Desk tab (part 2 D8).
    private func openDesk(_ decisionId: String?) {
        quickView.close()
        showingQuickView = false
        session.deskRequest = DeskRequest(decisionId: decisionId)
    }

    private func openChat(_ epic: RoadmapEpic) {
        openedEpicRoute = EpicChatRoute(
            id: epic.id,
            key: epic.key ?? "",
            title: epic.title,
            mode: epic.epicMode
        )
    }

    private func chipCounts(_ roadmap: ProjectsCore.Roadmap?) -> [EpicAttentionFilter: Int] {
        EpicModeFilter.chipCounts(
            rows: roadmap?.roadmap.epics ?? [],
            decisionCounts: quickView.counts.counts
        )
    }

    // MARK: - Toolbar

    private var switcher: some View {
        Menu {
            ForEach(model.projects) { project in
                Button {
                    session.roadmapProjectID = project.id
                } label: {
                    if project.id == selectedProject?.id {
                        Label(menuTitle(project), systemImage: "checkmark")
                    } else {
                        Text(menuTitle(project))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(selectedProject?.key ?? selectedProject?.title ?? "—")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(model.projects.isEmpty)
        .accessibilityLabel("Project \(selectedProject?.key ?? "")")
        .accessibilityIdentifier("roadmap-project-switcher")
    }

    /// "KEY · Title" in the switcher menu.
    private func menuTitle(_ project: TrackerItem) -> String {
        let key = project.key ?? ""
        let title = project.title ?? ""
        if key.isEmpty {
            return title
        }
        return title.isEmpty ? key : "\(key) · \(title)"
    }

    /// "N running" in the nav bar, hidden at zero (a muted healthy zero).
    @ViewBuilder
    private var runningBadge: some View {
        if let roadmap = selectedRoadmap {
            let running = RoadmapRows.runningCount(roadmap.roadmap)
            if running > 0 {
                Text("\(running) running")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.success)
                    .accessibilityIdentifier("roadmap-running-badge")
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if model.projects.isEmpty {
            projectsEmptyState
        } else if let project = selectedProject {
            VStack(spacing: 0) {
                if let error = model.error {
                    InlineErrorLine(text: error)
                        .padding(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
                }
                if project.tracker == "plane" {
                    planeList(project)
                } else {
                    nativeRoadmap(project)
                }
            }
        }
    }

    @ViewBuilder
    private var projectsEmptyState: some View {
        if model.hasLoadedProjects {
            ContentUnavailableView {
                Label("No projects", systemImage: "folder")
            } description: {
                Text("Pull to refresh.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .refreshable {
                await reload()
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func nativeRoadmap(_ project: TrackerItem) -> some View {
        let roadmap = model.roadmaps[project.id]
        return VStack(spacing: 0) {
            if let error = model.roadmapErrors[project.id] {
                InlineErrorLine(text: error)
                    .padding(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
            }
            EpicFilterChipRow(selection: $filter, counts: chipCounts(roadmap))
            if let roadmap {
                roadmapCards(roadmap)
            } else if model.roadmapErrors[project.id] == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    private func roadmapCards(_ roadmap: ProjectsCore.Roadmap) -> some View {
        let epics = roadmap.roadmap.epics
        let unplaced = RoadmapRows.openUnplaced(roadmap.roadmap)
        let sections = EpicModeFilter.sections(
            epics,
            filter: filter,
            decisionCounts: quickView.counts.counts
        )
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                if epics.isEmpty && unplaced.isEmpty {
                    emptyCard("No open epics")
                } else if sections.isEmpty {
                    emptyCard("No epics match this filter.")
                }
                ForEach(sections.indices, id: \.self) { index in
                    let section = sections[index]
                    if let mode = section.mode {
                        SectionHeaderLabel(
                            title: mode.roadmapTitle,
                            count: "\(section.rows.count)",
                            dot: mode.roadmapTint
                        )
                    }
                    ForEach(section.rows) { epic in
                        RoadmapEpicCard(
                            epic: epic,
                            tasksByFeature: roadmap.tasksByFeature,
                            decisionCount: quickView.counts.counts[epic.id] ?? 0,
                            expandedFeatures: $expandedFeatures,
                            expandedDone: $expandedDone,
                            onOpen: { ticket in openTicket(ticket) },
                            onChat: { openChat(epic) }
                        )
                    }
                }
                if filter == .all && !unplaced.isEmpty {
                    unplacedSection(unplaced)
                }
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 16, trailing: 12))
        }
        .refreshable {
            await reload()
        }
    }

    /// Unplaced / Intake at the bottom of All: open features that belong to no epic.
    private func unplacedSection(_ features: [RoadmapFeature]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeaderLabel(title: "Unplaced / Intake", count: "\(features.count)")
                .padding(.top, 6)
            ForEach(features) { feature in
                Button {
                    openTicket(QuickViewTicket(level: .feature, id: feature.id, key: feature.key, title: feature.title))
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(RoadmapRows.featureStatus(feature).tone.dotColor)
                            .frame(width: 6, height: 6)
                        Text(feature.key ?? String(feature.id.prefix(8)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                        Text(feature.title)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func emptyCard(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: 64)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
    }

    // MARK: - Plane project (no roadmap: the plain epic list)

    private func planeList(_ project: TrackerItem) -> some View {
        let list = model.epics[project.id]
        let error = model.epicErrors[project.id]
        return List {
            if let error {
                InlineErrorLine(text: error)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let list {
                if list.open.isEmpty && list.closed.isEmpty && error == nil {
                    planeEmptyRow
                }
                if !list.open.isEmpty {
                    Section {
                        ForEach(list.open) { epic in
                            planeEpicRow(epic)
                        }
                    } header: {
                        sectionHeader("Epics")
                    }
                }
                if !list.closed.isEmpty {
                    Section {
                        if closedExpanded {
                            ForEach(list.closed) { epic in
                                planeEpicRow(epic)
                            }
                        }
                    } header: {
                        closedHeader(count: list.closed.count)
                    }
                }
            } else if error == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable {
            await reload()
        }
    }

    private var planeEmptyRow: some View {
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

    private func planeEpicRow(_ epic: TrackerItem) -> some View {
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
            planeStatusCapsule(epic.status)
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

    private func planeStatusCapsule(_ status: TrackerItemStatus) -> some View {
        Text(status.rawValue)
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(planeStatusColor(status))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Theme.card)
            )
    }

    private func planeStatusColor(_ status: TrackerItemStatus) -> Color {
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
