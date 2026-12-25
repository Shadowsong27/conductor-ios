import SwiftUI
import ConductorCore

@MainActor
struct ProjectsListView: View {
    @ObservedObject var model: ProjectsModel

    var body: some View {
        Group {
            if !model.hasLoadedProjects && model.error == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                listContent
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .task {
            if !model.hasLoadedProjects {
                await model.reloadProjects()
            }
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
            if model.projects.isEmpty {
                if model.hasLoadedProjects && model.error == nil {
                    emptyStateRow
                }
            } else {
                ForEach(model.projects) { project in
                    NavigationLink {
                        ProjectDetailView(model: model, project: project)
                    } label: {
                        projectRow(project)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await model.reloadProjects()
        }
    }

    private var emptyStateRow: some View {
        ContentUnavailableView {
            Label("No projects", systemImage: "folder")
        } description: {
            Text("Pull to refresh.")
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func projectRow(_ project: TrackerItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(project.title ?? "")
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .lineLimit(2)
            Spacer(minLength: 8)
            if let key = project.key, !key.isEmpty {
                Text(key)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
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
        .contentShape(Rectangle())
    }
}
