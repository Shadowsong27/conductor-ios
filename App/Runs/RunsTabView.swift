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
            Picker("View", selection: $selection) {
                ForEach(Page.allCases, id: \.self) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.background)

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
