import Foundation

/// Decodes a JSON array while skipping elements that fail to decode.
///
/// A single malformed row must not fail the whole list (design D2).
public struct LossyArray<Element: Decodable & Sendable>: Decodable, Sendable {
    public let values: [Element]

    public init(values: [Element]) {
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var collected: [Element] = []
        while !container.isAtEnd {
            if let value = try? container.decode(Element.self) {
                collected.append(value)
            } else if (try? container.decode(SkipElement.self)) == nil {
                break
            }
        }
        self.values = collected
    }

    private struct SkipElement: Decodable {}
}
