import Foundation

public enum CodingTurnEvent: Sendable, Equatable {
    case meta(model: String)
    case text(String)
    case tool(id: String, name: String, path: String?, inputText: String? = nil)
    case toolResult(
        id: String,
        isError: Bool,
        resultText: String? = nil,
        resultChars: Int? = nil,
        inputText: String? = nil
    )
    case compact(trigger: String)
    case done(sessionId: String, isError: Bool, result: String)
    case error(code: String?, message: String)
    case other

    public static func decode(line: String) -> CodingTurnEvent {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return .other
        }
        guard let payload = try? JSONDecoder().decode(LinePayload.self, from: data) else {
            return .other
        }
        switch payload.type {
        case "meta":
            return .meta(model: payload.model ?? "")
        case "text":
            return .text(payload.text ?? "")
        case "tool":
            return .tool(
                id: payload.id ?? "",
                name: payload.name ?? "",
                path: payload.path,
                inputText: payload.inputText
            )
        case "tool_result":
            return .toolResult(
                id: payload.id ?? "",
                isError: payload.isError ?? false,
                resultText: payload.resultText,
                resultChars: payload.resultChars,
                inputText: payload.inputText
            )
        case "compact":
            return .compact(trigger: payload.trigger ?? "")
        case "done":
            return .done(
                sessionId: payload.sessionId ?? "",
                isError: payload.isError ?? false,
                result: payload.result ?? ""
            )
        case "error":
            return .error(
                code: payload.code,
                message: payload.message ?? ""
            )
        default:
            return .other
        }
    }
}

private struct LinePayload: Decodable {
    let type: String
    let model: String?
    let text: String?
    let id: String?
    let name: String?
    let path: String?
    let isError: Bool?
    let trigger: String?
    let sessionId: String?
    let result: String?
    let message: String?
    let code: String?
    let inputText: String?
    let resultText: String?
    let resultChars: Int?

    enum CodingKeys: String, CodingKey {
        case type
        case model
        case text
        case id
        case name
        case path
        case isError
        case trigger
        case sessionId
        case result
        case message
        case code
        case inputText
        case resultText
        case resultChars
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = container.lenientString(forKey: .type)
        model = container.lenientOptionalString(forKey: .model)
        text = container.lenientOptionalString(forKey: .text)
        id = container.lenientOptionalString(forKey: .id)
        name = container.lenientOptionalString(forKey: .name)
        path = container.lenientOptionalString(forKey: .path)
        isError = container.lenientBool(forKey: .isError)
        trigger = container.lenientOptionalString(forKey: .trigger)
        sessionId = container.lenientOptionalString(forKey: .sessionId)
        result = container.lenientOptionalString(forKey: .result)
        message = container.lenientOptionalString(forKey: .message)
        code = container.lenientOptionalString(forKey: .code)
        inputText = container.lenientOptionalString(forKey: .inputText)
        resultText = container.lenientOptionalString(forKey: .resultText)
        resultChars = lenientDecode(Int.self, from: container, forKey: .resultChars)
    }
}

public struct LiveTurn: Sendable, Equatable {
    public private(set) var model: String?
    public private(set) var parts: [CodingPart]
    public private(set) var isEnded: Bool

    public init() {
        self.model = nil
        self.parts = []
        self.isEnded = false
    }

    public var message: CodingMessage {
        let text = parts.compactMap { part -> String? in
            if case .text(let value) = part {
                return value
            }
            return nil
        }.joined()
        return CodingMessage(role: "assistant", text: text, parts: parts, createdAt: nil)
    }

    public mutating func apply(_ event: CodingTurnEvent) {
        guard !isEnded else {
            return
        }
        switch event {
        case .meta(let model):
            self.model = model

        case .text(let text):
            guard !text.isEmpty else {
                return
            }
            if let last = parts.indices.last, case .text(let existing) = parts[last] {
                parts[last] = .text(existing + text)
            } else {
                parts.append(.text(text))
            }

        case .tool(let id, let name, let path, let inputText):
            let tool = CodingToolCall(
                id: id,
                name: name,
                path: path,
                isError: true,
                isFinished: false,
                inputSummary: "",
                resultChars: nil,
                inputText: inputText
            )
            parts.append(.tool(tool))

        case .toolResult(let id, let isError, let resultText, let resultChars, let inputText):
            guard let index = parts.lastIndex(where: { part in
                if case .tool(let tool) = part {
                    return tool.id == id
                }
                return false
            }), case .tool(let tool) = parts[index] else {
                return
            }
            parts[index] = .tool(
                CodingToolCall(
                    id: tool.id,
                    name: tool.name,
                    path: tool.path,
                    isError: isError,
                    isFinished: true,
                    inputSummary: tool.inputSummary,
                    resultChars: resultChars,
                    inputText: tool.inputText ?? inputText,
                    resultText: resultText
                )
            )

        case .compact(let trigger):
            if ["auto", "manual", "idle"].contains(trigger) {
                parts.append(.compact(trigger: trigger))
            }

        case .done(_, let isError, let result):
            isEnded = true
            if isError {
                let text = result.isEmpty ? "The run ended with an error." : result
                parts.append(.text(text))
            }

        case .error(_, let message):
            isEnded = true
            if !message.isEmpty {
                parts.append(.text(message))
            }

        case .other:
            return
        }
    }
}
