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
    public static let peekLimit = TerminalSize(cols: 240, rows: 120)
    public static let herdrPeek = TerminalSize(cols: 160, rows: 50)

    public let cols: Int
    public let rows: Int

    public init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
    }

    /// Bounds a reported pane size to what Peek can lay out.
    public var clampedForPeek: TerminalSize {
        TerminalSize(
            cols: max(2, min(Self.peekLimit.cols, cols)),
            rows: max(2, min(Self.peekLimit.rows, rows))
        )
    }
}
