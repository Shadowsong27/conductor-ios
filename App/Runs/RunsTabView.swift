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
                .background(Theme.sidebar)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 1)
                }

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
