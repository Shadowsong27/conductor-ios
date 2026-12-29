import Foundation

/// Decodes a JSON array while skipping elements that fail to decode.
///
/// A single malformed row must not fail the whole list (design D2).
public struct LossyArray<Element: Decodable & Sendable>: Decodable, Sendable {
    public let values: [Element]
    /// Count of JSON array elements before skipped malformed rows are dropped.
    public let rawCount: Int

    public init(values: [Element]) {
        self.values = values
        self.rawCount = values.count
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var collected: [Element] = []
        var rawCount = 0
        while !container.isAtEnd {
            if let value = try? container.decode(Element.self) {
                collected.append(value)
                rawCount += 1
            } else if (try? container.decode(SkipElement.self)) != nil {
                rawCount += 1
            } else {
                break
            }
        }
        self.values = collected
        self.rawCount = rawCount
    }

    private struct SkipElement: Decodable {}
}
