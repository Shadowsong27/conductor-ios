import SwiftUI
import ConductorCore

@MainActor
struct RunsTabView: View {
    private enum Page: String, CaseIterable {
        case runs = "Runs"
        case projects = "Projects"
    }

    @EnvironmentObject private var session: AppSession
    @State private var selection: Page = .runs

    var body: some View {
        VStack(spacing: 0) {
            SegmentedSwitcher(options: Page.allCases, selection: $selection) { $0.rawValue }

            switch selection {
            case .runs:
                RunsListView(model: session.runsModel)
            case .projects:
                ProjectsListView(model: session.projectsModel)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}
