import SwiftUI
import ConductorCore

@MainActor
extension EpicMode {
    /// The mode name on a Roadmap card and its section header.
    var roadmapTitle: String {
        switch self {
        case .autopilot: return "Autopilot"
        case .standard: return "Standard"
        case .paused: return "Paused"
        }
    }

    /// The mode tone: primary for Autopilot, success for Standard, muted for Paused.
    var roadmapTint: Color {
        switch self {
        case .autopilot: return Theme.primary
        case .standard: return Theme.success
        case .paused: return Theme.mutedForeground
        }
    }
}

@MainActor
extension TicketStatusPill.Tone {
    /// The dot of a feature or task row (board `.task-dot`).
    var dotColor: Color {
        switch self {
        case .neutral: return Theme.mutedForeground.opacity(0.5)
        case .primary: return Theme.primary
        case .warning: return Theme.needsYou
        case .success: return Theme.success
        case .destructive: return Theme.destructive
        }
    }
}

/// One epic on the Mobile Roadmap (board `roadmapCardHtml`, HARN-5398 D8). Every row tap goes to
/// `onOpen`, which opens the Ticket Quick-View. Expansion state is owned by `RoadmapView`.
struct RoadmapEpicCard: View {
    let epic: RoadmapEpic
    let tasksByFeature: [String: [RoadmapTask]]
    let decisionCount: Int
    @Binding var expandedFeatures: Set<String>
    @Binding var expandedDone: Set<String>
    let onOpen: (QuickViewTicket) -> Void
    let onChat: () -> Void

    private var openRows: [RoadmapFeature] {
        RoadmapRows.openFeatures(epic)
    }

    private var doneRows: [RoadmapFeature] {
        RoadmapRows.finishedFeatures(epic)
    }

    private var keyText: String {
        epic.key ?? String(epic.id.prefix(8))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !openRows.isEmpty {
                rule
                VStack(spacing: 0) {
                    ForEach(Array(openRows.enumerated()), id: \.element.id) { index, feature in
                        if index > 0 {
                            rule
                        }
                        featureRow(feature)
                    }
                }
            }
            if !doneRows.isEmpty {
                rule
                doneFooter
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private var rule: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(height: 1)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Button {
                    onOpen(QuickViewTicket(level: .epic, id: epic.id, key: epic.key, title: epic.title))
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(keyText)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(epic.epicMode.roadmapTint)
                            .lineLimit(1)
                        Text(epic.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                Text("\(epic.done)/\(epic.counted)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
            }
            HStack(spacing: 6) {
                modePill
                if epic.running > 0 {
                    Text("\(epic.running) running")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.success)
                }
                Spacer(minLength: 8)
                chatButton
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
    }

    private var modePill: some View {
        let mode = epic.epicMode
        let isPaused = mode == .paused
        return Text(mode.roadmapTitle)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(isPaused ? Theme.mutedForeground : mode.roadmapTint)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(isPaused ? Theme.background : mode.roadmapTint.opacity(0.14)))
            .overlay(
                Capsule().strokeBorder(
                    isPaused ? Theme.border : mode.roadmapTint.opacity(0.35),
                    lineWidth: 1
                )
            )
            .fixedSize()
    }

    private var chatButton: some View {
        let badge = EpicDecisionCounts.badgeText(decisionCount)
        return Button(action: onChat) {
            HStack(spacing: 5) {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13, weight: .semibold))
                Text("Chat")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                if let badge {
                    CornerCountBadge(text: badge, ring: Theme.card)
                        .offset(x: 6, y: -6)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            decisionCount > 0
                ? "Chat, \(EpicDecisionCounts.waitingText(decisionCount))"
                : "Chat"
        )
        .accessibilityIdentifier("roadmap-chat-\(keyText)")
    }

    // MARK: - Features and tasks

    private func featureRow(_ feature: RoadmapFeature) -> some View {
        let tasks = tasksByFeature[feature.id] ?? []
        let expanded = expandedFeatures.contains(feature.id)
        let chips = RoadmapRows.blockerChips(feature)
        let featureKey = feature.key ?? String(feature.id.prefix(8))
        return VStack(alignment: .leading, spacing: 5) {
            Button {
                onOpen(QuickViewTicket(level: .feature, id: feature.id, key: feature.key, title: feature.title))
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(featureKey)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        StatusPill(pill: RoadmapRows.featureStatus(feature))
                    }
                    Text(feature.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !chips.isEmpty || !tasks.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        blockerChip(chip)
                    }
                    Spacer(minLength: 8)
                    if !tasks.isEmpty {
                        tasksToggle(id: feature.id, key: featureKey, count: tasks.count, expanded: expanded)
                    }
                }
            }
            if expanded, !tasks.isEmpty {
                taskStack(tasks)
            }
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12))
    }

    private func blockerChip(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(Theme.mutedForeground)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .fixedSize()
    }

    private func tasksToggle(id: String, key: String, count: Int, expanded: Bool) -> some View {
        Button {
            if expanded {
                expandedFeatures.remove(id)
            } else {
                expandedFeatures.insert(id)
            }
        } label: {
            Text("\(RoadmapRows.tasksLabel(count)) \(expanded ? "▾" : "▸")")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.primary.opacity(0.12))
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            expanded
                ? "Hide the \(count) tasks of \(key)"
                : "Show the \(count) tasks of \(key)"
        )
        .accessibilityIdentifier("roadmap-tasks-toggle-\(key)")
    }

    private func taskStack(_ tasks: [RoadmapTask]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(tasks) { task in
                taskRow(task)
            }
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Theme.border)
                .frame(width: 2)
        }
    }

    private func taskRow(_ task: RoadmapTask) -> some View {
        let tone = RoadmapRows.taskStatus(task).tone
        return Button {
            onOpen(QuickViewTicket(level: .task, id: task.id, key: task.key, title: task.title))
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(tone.dotColor)
                    .frame(width: 6, height: 6)
                Text(task.key ?? String(task.id.prefix(8)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                Text(task.title)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Done footer

    private var doneFooter: some View {
        let isOpen = expandedDone.contains(epic.id)
        return VStack(spacing: 0) {
            Button {
                if isOpen {
                    expandedDone.remove(epic.id)
                } else {
                    expandedDone.insert(epic.id)
                }
            } label: {
                HStack(spacing: 0) {
                    Text("\(isOpen ? "▾" : "▸") \(RoadmapRows.doneLabel(doneRows.count))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.mutedForeground)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                ForEach(doneRows) { feature in
                    doneRow(feature)
                }
            }
        }
    }

    private func doneRow(_ feature: RoadmapFeature) -> some View {
        Button {
            onOpen(QuickViewTicket(level: .feature, id: feature.id, key: feature.key, title: feature.title))
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.success)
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
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
