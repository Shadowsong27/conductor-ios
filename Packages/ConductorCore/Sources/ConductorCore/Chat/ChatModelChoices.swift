import Foundation

/// One harness and its models, as offered by the Model sheet of an Epic Chat.
public struct ChatModelGroup: Equatable, Sendable {
    public let harness: CodingHarness
    public let models: [CodingModelOption]

    public init(harness: CodingHarness, models: [CodingModelOption]) {
        self.harness = harness
        self.models = models
    }
}

/// Model and effort choices for the shared picker sheets.
public enum ChatModelChoices {
    /// Chat-ready harnesses in server order, with the pick's own harness appended last when the
    /// options list it and it is not chat-ready (Conductor Web's `pickerBase`). Harnesses with no
    /// models are left out.
    public static func epicGroups(options: CodingChatOptions?, pickHarness: String?) -> [ChatModelGroup] {
        guard let options else {
            return []
        }
        var offered = options.harnesses.filter(\.chatReady)
        if let pickHarness,
           let own = options.option(for: CodingHarness(rawValue: pickHarness)),
           !own.chatReady
        {
            offered.append(own)
        }
        return offered.compactMap { option in
            option.models.isEmpty ? nil : ChatModelGroup(harness: option.harness, models: option.models)
        }
    }

    /// Efforts the named model offers, or an empty list when the harness or model is unknown.
    public static func efforts(options: CodingChatOptions?, harness: CodingHarness, model: String) -> [String] {
        options?.option(for: harness)?.models.first { $0.model == model }?.efforts ?? []
    }
}
