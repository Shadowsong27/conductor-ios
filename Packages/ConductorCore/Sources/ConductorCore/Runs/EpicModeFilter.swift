import Foundation

/// The attention chips above the epic lists: All, Needs you, and one chip per epic mode.
public enum EpicAttentionFilter: String, CaseIterable, Sendable {
    case all
    case needsYou
    case autopilot
    case standard
    case paused

    /// Chip label, in board order.
    public var label: String {
        switch self {
        case .all: return "All"
        case .needsYou: return "Needs you"
        case .autopilot: return "Autopilot"
        case .standard: return "Standard"
        case .paused: return "Paused"
        }
    }
}

/// A row the attention filter can classify: the Roadmap epic or the Conductor tab's epic row.
public protocol EpicFilterRow {
    var filterEpicId: String { get }
    var filterMode: EpicMode { get }
}

extension RoadmapEpic: EpicFilterRow {
    public var filterEpicId: String { id }
    public var filterMode: EpicMode { epicMode }
}

extension EpicChatRow: EpicFilterRow {
    public var filterEpicId: String { id }
    public var filterMode: EpicMode { mode }
}

extension EpicMode {
    /// Section order for the All view: Autopilot, then Standard, then Paused.
    public var sectionRank: Int {
        switch self {
        case .autopilot: return 0
        case .standard: return 1
        case .paused: return 2
        }
    }
}

/// One section of the filtered list. `mode` is nil for a filtered (non-All) list.
public struct EpicModeSection<Row>: Equatable, Sendable where Row: Equatable & Sendable {
    public let mode: EpicMode?
    public let rows: [Row]

    public init(mode: EpicMode?, rows: [Row]) {
        self.mode = mode
        self.rows = rows
    }
}

public enum EpicModeFilter {
    /// Live chip counts. All is the row count; Needs you is the sum of open decisions over the rows
    /// (the same number the Desk badge shows for those epics); each mode counts its rows.
    public static func chipCounts<Row: EpicFilterRow>(
        rows: [Row],
        decisionCounts: [String: Int]
    ) -> [EpicAttentionFilter: Int] {
        var counts: [EpicAttentionFilter: Int] = [:]
        counts[.all] = rows.count
        counts[.needsYou] = rows.reduce(0) { $0 + (decisionCounts[$1.filterEpicId] ?? 0) }
        counts[.autopilot] = rows.filter { $0.filterMode == .autopilot }.count
        counts[.standard] = rows.filter { $0.filterMode == .standard }.count
        counts[.paused] = rows.filter { $0.filterMode == .paused }.count
        return counts
    }

    /// Keeps the rows one chip selects, in input order.
    public static func filter<Row: EpicFilterRow>(
        _ rows: [Row],
        by selected: EpicAttentionFilter,
        decisionCounts: [String: Int]
    ) -> [Row] {
        switch selected {
        case .all:
            return rows
        case .needsYou:
            return rows.filter { (decisionCounts[$0.filterEpicId] ?? 0) > 0 }
        case .autopilot:
            return rows.filter { $0.filterMode == .autopilot }
        case .standard:
            return rows.filter { $0.filterMode == .standard }
        case .paused:
            return rows.filter { $0.filterMode == .paused }
        }
    }

    /// The grouped list. All gives one section per mode in Autopilot, Standard, Paused order
    /// (empty sections dropped). Any other chip gives one unlabelled section. Inside every section
    /// the epics with more open decisions come first; ties keep input order. There is no cap.
    public static func sections<Row: EpicFilterRow & Equatable & Sendable>(
        _ rows: [Row],
        filter selected: EpicAttentionFilter,
        decisionCounts: [String: Int]
    ) -> [EpicModeSection<Row>] {
        let kept = filter(rows, by: selected, decisionCounts: decisionCounts)
        guard selected == .all else {
            let ordered = waitingFirst(kept, decisionCounts: decisionCounts)
            return ordered.isEmpty ? [] : [EpicModeSection(mode: nil, rows: ordered)]
        }
        var sections: [EpicModeSection<Row>] = []
        for mode in [EpicMode.autopilot, .standard, .paused] {
            let inMode = kept.filter { $0.filterMode == mode }
            guard !inMode.isEmpty else {
                continue
            }
            sections.append(
                EpicModeSection(
                    mode: mode,
                    rows: waitingFirst(inMode, decisionCounts: decisionCounts)
                )
            )
        }
        return sections
    }

    /// Stable sort by open decision count, descending.
    private static func waitingFirst<Row: EpicFilterRow>(
        _ rows: [Row],
        decisionCounts: [String: Int]
    ) -> [Row] {
        rows.enumerated().sorted { lhs, rhs in
            let left = decisionCounts[lhs.element.filterEpicId] ?? 0
            let right = decisionCounts[rhs.element.filterEpicId] ?? 0
            if left != right {
                return left > right
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}
