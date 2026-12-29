import Foundation

public struct EpicPlacedActions: Equatable, Sendable {
    public var header: [EpicAction]
    public var anchored: [Int: [EpicAction]]
    public var footer: [EpicAction]

    public init(
        header: [EpicAction] = [],
        anchored: [Int: [EpicAction]] = [:],
        footer: [EpicAction] = []
    ) {
        self.header = header
        self.anchored = anchored
        self.footer = footer
    }
}

public enum EpicActionPlacement {
    /// Places each autonomous action under the last assistant reply of the turn it falls in.
    ///
    /// A turn starts at a user message. An action belongs to the last turn that started at or
    /// before its time. An action before the first turn, or with no time, goes to the header.
    /// An action whose turn has no stored reply goes to the footer.
    public static func place(
        messages: [CodingMessage],
        actions: [EpicAction]
    ) -> EpicPlacedActions {
        struct TurnStart {
            let index: Int
            let at: Date?
        }
        let starts: [TurnStart] = messages.enumerated().compactMap { index, message in
            guard message.isUser else {
                return nil
            }
            return TurnStart(index: index, at: message.createdAt)
        }

        var result = EpicPlacedActions()
        for action in actions {
            guard let moment = action.at else {
                result.header.append(action)
                continue
            }
            var turn = -1
            for (index, start) in starts.enumerated() {
                if let at = start.at, at <= moment {
                    turn = index
                }
            }
            guard turn >= 0 else {
                result.header.append(action)
                continue
            }
            let startIndex = starts[turn].index
            let endIndex = turn + 1 < starts.count ? starts[turn + 1].index : messages.count
            var anchor: Int?
            if startIndex < endIndex {
                for index in startIndex..<endIndex where messages[index].isAssistant {
                    anchor = index
                }
            }
            if let anchor {
                result.anchored[anchor, default: []].append(action)
            } else {
                result.footer.append(action)
            }
        }
        return result
    }
}
