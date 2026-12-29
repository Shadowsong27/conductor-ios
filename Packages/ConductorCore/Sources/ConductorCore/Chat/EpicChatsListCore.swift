import Foundation

public struct EpicChatRow: Equatable, Sendable, Identifiable {
    public let id: String
    public let projectId: String
    public let key: String?
    public let title: String
    public let mode: EpicMode
    public let running: Int
    public let done: Int
    public let counted: Int
    public let decisions: Int
    public let hasBrief: Bool
    public var hasOpenSession: Bool
    public var repliedAt: Date?

    public init(
        id: String,
        projectId: String,
        key: String? = nil,
        title: String = "",
        mode: EpicMode = .paused,
        running: Int = 0,
        done: Int = 0,
        counted: Int = 0,
        decisions: Int = 0,
        hasBrief: Bool = false,
        hasOpenSession: Bool = false,
        repliedAt: Date? = nil
    ) {
        self.id = id
        self.projectId = projectId
        self.key = key
        self.title = title
        self.mode = mode
        self.running = running
        self.done = done
        self.counted = counted
        self.decisions = decisions
        self.hasBrief = hasBrief
        self.hasOpenSession = hasOpenSession
        self.repliedAt = repliedAt
    }

    public init(projectId: String, epic: RoadmapEpic) {
        self.init(
            id: epic.id,
            projectId: projectId,
            key: epic.key,
            title: epic.title,
            mode: epic.epicMode,
            running: epic.running,
            done: epic.done,
            counted: epic.counted,
            decisions: epic.decisionCount,
            hasBrief: epic.hasNorthStarBrief
        )
    }
}

private enum RoadmapFetch: Sendable {
    case success([RoadmapEpic])
    case failure(String)
    case cancelled
}

private struct RoadmapFetchResult: Sendable {
    let project: TrackerItem
    let fetch: RoadmapFetch
}

@MainActor
public final class EpicChatsListCore {
    public static let roadmapConcurrency = 4

    public struct State: Equatable, Sendable {
        public var rows: [EpicChatRow] = []
        public var error: String?
        public var isLoading: Bool = false
        public var hasLoaded: Bool = false
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?

    private let client: ConductorAPIClient
    private var replyReadSequence: [String: Int] = [:]
    private var loadSequence = 0

    public init(client: ConductorAPIClient) {
        self.client = client
        self.state = State()
    }

    public func load() async {
        loadSequence += 1
        let sequence = loadSequence
        state.isLoading = true
        state.error = nil
        let projects: [TrackerItem]
        do {
            projects = try await client.projects()
        } catch is CancellationError {
            guard sequence == loadSequence else {
                return
            }
            state.isLoading = false
            return
        } catch {
            guard sequence == loadSequence else {
                return
            }
            state.error = conductorErrorMessage(for: error)
            state.isLoading = false
            state.hasLoaded = true
            return
        }
        guard sequence == loadSequence else {
            return
        }

        let native = projects.filter { $0.tracker != "plane" }
        var rows: [EpicChatRow] = []
        var firstFailure: String?
        let batchSize = Self.roadmapConcurrency
        var start = 0
        while start < native.count {
            let end = min(start + batchSize, native.count)
            let batch = Array(native[start..<end])
            let client = self.client
            let results: [RoadmapFetchResult] = await withTaskGroup(
                of: RoadmapFetchResult.self
            ) { group in
                for project in batch {
                    group.addTask {
                        do {
                            let epics = try await client.projectRoadmap(
                                projectID: project.id,
                                includeClosed: false
                            )
                            return RoadmapFetchResult(project: project, fetch: .success(epics))
                        } catch is CancellationError {
                            return RoadmapFetchResult(project: project, fetch: .cancelled)
                        } catch {
                            return RoadmapFetchResult(
                                project: project,
                                fetch: .failure(conductorErrorMessage(for: error))
                            )
                        }
                    }
                }
                var collected: [RoadmapFetchResult] = []
                for await result in group {
                    collected.append(result)
                }
                return collected
            }
            guard sequence == loadSequence else {
                return
            }
            for result in results {
                switch result.fetch {
                case .success(let epics):
                    for epic in epics {
                        rows.append(EpicChatRow(projectId: result.project.id, epic: epic))
                    }
                case .failure(let message):
                    if firstFailure == nil {
                        firstFailure = message
                    }
                case .cancelled:
                    break
                }
            }
            start = end
        }

        rows.sort { lhs, rhs in
            let leftRank = Self.modeRank(lhs.mode)
            let rightRank = Self.modeRank(rhs.mode)
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            if lhs.running != rhs.running {
                return lhs.running > rhs.running
            }
            let leftKey = lhs.key ?? ""
            let rightKey = rhs.key ?? ""
            if leftKey != rightKey {
                return leftKey < rightKey
            }
            return lhs.id < rhs.id
        }

        let previous = Dictionary(
            state.rows.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        rows = rows.map { row in
            guard row.mode != .paused, let old = previous[row.id] else {
                return row
            }
            var updated = row
            updated.hasOpenSession = old.hasOpenSession
            updated.repliedAt = old.repliedAt
            return updated
        }

        guard sequence == loadSequence else {
            return
        }
        state.rows = rows
        state.error = firstFailure
        state.isLoading = false
        state.hasLoaded = true
    }

    public func loadReplyTime(for epicId: String) async {
        guard let index = state.rows.firstIndex(where: { $0.id == epicId }) else {
            return
        }
        guard state.rows[index].mode != .paused else {
            return
        }
        replyReadSequence[epicId, default: 0] += 1
        let sequence = replyReadSequence[epicId]
        do {
            let sessions = try await client.epicSessions(epicId: epicId)
            guard replyReadSequence[epicId] == sequence else {
                return
            }
            guard let current = state.rows.firstIndex(where: { $0.id == epicId }) else {
                return
            }
            guard state.rows[current].mode != .paused else {
                return
            }
            state.rows[current].repliedAt = sessions.compactMap(\.lastTurnAt).max()
            state.rows[current].hasOpenSession = sessions.contains { $0.isOpen }
        } catch is CancellationError {
            return
        } catch {
            guard replyReadSequence[epicId] == sequence else {
                return
            }
            guard let current = state.rows.firstIndex(where: { $0.id == epicId }) else {
                return
            }
            guard state.rows[current].mode != .paused else {
                return
            }
            state.rows[current].repliedAt = nil
            return
        }
    }

    private static func modeRank(_ mode: EpicMode) -> Int {
        switch mode {
        case .autopilot: return 0
        case .standard: return 1
        case .paused: return 2
        }
    }
}
