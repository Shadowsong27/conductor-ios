import Foundation

public enum TerminalTarget: Sendable, Equatable, Hashable {
    case conductor(id: String)
    case external(
        name: String,
        source: ExternalTerminalSource = .tmux,
        workspaceId: String? = nil
    )
}

public enum TerminalMode: Sendable, Equatable, Hashable {
    case peek
    case fit
}

public struct TerminalSize: Sendable, Equatable, Hashable {
    public let cols: Int
    public let rows: Int

    public init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
    }
}
