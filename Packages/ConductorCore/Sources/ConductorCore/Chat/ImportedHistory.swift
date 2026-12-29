import Foundation

/// Places the two dividers around the imported part of a resumed coding-chat transcript.
public enum ImportedHistory {
    public static func markers(
        _ messages: [CodingMessage]
    ) -> (importedStart: Int?, importedCount: Int, resumedAt: Int?) {
        guard let firstImported = messages.firstIndex(where: \.imported) else {
            return (nil, 0, nil)
        }
        let importedCount = messages.filter(\.imported).count
        let lastImported = messages.lastIndex(where: \.imported) ?? firstImported
        let resumedAt = messages.indices
            .first { $0 > lastImported && !messages[$0].imported }
        return (firstImported, importedCount, resumedAt)
    }
}
