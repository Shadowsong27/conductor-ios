import Foundation

public struct SeenMarker: Sendable, Equatable {
    public private(set) var hasMarked = false
    public private(set) var lastMarkedTurnAt: Date?

    public init() {}

    public mutating func nextMark(
        isActive: Bool,
        chatId: String,
        lastTurnAt: Date?
    ) -> (id: String, lastTurnAt: Date?)? {
        guard isActive else {
            return nil
        }
        guard !hasMarked || lastTurnAt != lastMarkedTurnAt else {
            return nil
        }
        hasMarked = true
        lastMarkedTurnAt = lastTurnAt
        return (chatId, lastTurnAt)
    }
}
