import Foundation

/// Card rules for the Mobile Roadmap (HARN-5398 D5). They follow Web `roadmap-mobile-list.tsx`.
public enum RoadmapRows {
    /// Features still open: no outcome yet, in server order.
    public static func openFeatures(_ epic: RoadmapEpic) -> [RoadmapFeature] {
        epic.features.filter { $0.outcome == nil }
    }

    /// Features finished with an outcome, in server order.
    public static func finishedFeatures(_ epic: RoadmapEpic) -> [RoadmapFeature] {
        epic.features.filter { $0.outcome != nil }
    }

    /// "after KEY" chips for the direct blockers. Blockers are deduped by id (the first kept), then
    /// chain rows (`via_blocker_id`) and rows that wait on a task are left out.
    public static func blockerChips(_ feature: RoadmapFeature) -> [String] {
        var seen = Set<String>()
        var labels: [String] = []
        for blocker in feature.blockers where seen.insert(blocker.id).inserted {
            guard blocker.viaBlockerId == nil, blocker.waitingTaskId == nil else {
                continue
            }
            labels.append("after \(blocker.key ?? String(blocker.id.prefix(8)))")
        }
        return labels
    }

    public static func featureStatus(_ feature: RoadmapFeature) -> TicketStatusPill {
        TicketQuickViewCore.statusPill(
            status: TrackerItemStatus(rawValue: feature.status),
            outcome: feature.outcome
        )
    }

    public static func taskStatus(_ task: RoadmapTask) -> TicketStatusPill {
        TicketQuickViewCore.statusPill(
            status: TrackerItemStatus(rawValue: task.status),
            outcome: task.outcome
        )
    }

    /// Running epics' features plus the running unplaced features. This is the nav bar badge.
    public static func runningCount(_ roadmap: ProjectRoadmap) -> Int {
        let inEpics = roadmap.epics.reduce(0) { $0 + $1.running }
        return inEpics + roadmap.unplaced.filter(\.isRunning).count
    }

    /// Unplaced features with no outcome yet, in server order.
    public static func openUnplaced(_ roadmap: ProjectRoadmap) -> [RoadmapFeature] {
        roadmap.unplaced.filter { $0.outcome == nil }
    }

    public static func tasksLabel(_ count: Int) -> String {
        count == 1 ? "1 task" : "\(count) tasks"
    }

    public static func doneLabel(_ count: Int) -> String {
        "✓ \(count) done"
    }
}
