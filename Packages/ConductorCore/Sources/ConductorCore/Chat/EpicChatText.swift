import Foundation

public enum EpicChatText {
    public struct CardText: Equatable, Sendable {
        public let title: String
        public let summary: String

        public init(title: String, summary: String) {
            self.title = title
            self.summary = summary
        }
    }

    // MARK: - Card words (D6)

    private static let titleLimit = 90
    private static let unsureSentence = "Autopilot was not sure, so it left this to you."

    private static let redLineSentences: [String: String] = [
        "secrets_or_access": "It touches secrets or access.",
        "money": "It involves money.",
        "irreversible_production": "It would change production in a way that cannot be undone.",
        "self_deploy_or_live_host": "It would deploy or change a live host.",
        "circuit_breaker": "A safety circuit breaker tripped.",
    ]

    private static let gateReasonSentences: [String: String] = [
        "approval_gate": "It needs your approval.",
        "release_closeout_manual": "Release closeout is set to manual.",
        "shadow": "The gate only logs for now, so every decision stays with you.",
        "gate_off": "The gate only logs for now, so every decision stays with you.",
        "guard_disabled": "The gate only logs for now, so every decision stays with you.",
    ]

    public static func handoffSentence(redLine: String?, reason: String?) -> String {
        if let redLine {
            return redLineSentences[redLine] ?? unsureSentence
        }
        guard let reason else {
            return unsureSentence
        }
        if reason.hasPrefix("declined:") {
            let tail = String(reason.dropFirst("declined:".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return tail.isEmpty ? unsureSentence : tail
        }
        return gateReasonSentences[reason] ?? unsureSentence
    }

    public static func card(for action: EpicAction) -> CardText {
        if action.kind == .handoff {
            let sentence = handoffSentence(redLine: action.redLine, reason: action.reason)
            let title = action.itemKey == nil
                ? "Passed a card to your Desk"
                : "Passed \(action.itemKey ?? "") to your Desk"
            let body = action.itemTitle == nil
                ? sentence
                : "\(action.itemTitle ?? ""): \(sentence)"
            return CardText(
                title: title,
                summary: action.settled ? "\(body) It is settled." : body
            )
        }

        let decisionText = action.decision?.decision ?? ""
        let rationale = action.decision?.rationale ?? ""

        if action.kind == .wave {
            let keys = action.filed
            let shown = keys.prefix(3).joined(separator: " / ")
            let more = keys.count > 3 ? " +\(keys.count - 3) more" : ""
            let title = keys.isEmpty
                ? "Planned a next wave"
                : "Filed \(shown)\(more) for next wave"
            return CardText(title: title, summary: beforeItemList(decisionText))
        }

        if action.kind == .decision,
           let decision = action.decision,
           decision.question.lowercased().hasPrefix("[operator] next wave")
        {
            return CardText(
                title: "Filed the next wave you asked for",
                summary: rationale
            )
        }

        let head = firstLine(decisionText)
        let summary: String
        if head.cut || head.multiline {
            summary = [decisionText, rationale]
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n")
        } else {
            summary = rationale
        }
        if action.kind == .answer {
            let label = action.itemKey == nil
                ? "Answered a Desk card"
                : "Answered \(action.itemKey ?? "")"
            return CardText(title: "\(label) · \(head.line)", summary: summary)
        }
        return CardText(title: "Decided · \(head.line)", summary: summary)
    }

    private static func firstLine(_ value: String) -> (line: String, cut: Bool, multiline: Bool) {
        let lines = value.components(separatedBy: "\n")
        let head = (lines.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let multiline = lines.count > 1
        if head.count <= titleLimit {
            return (head, false, multiline)
        }
        let clipped = String(head.prefix(titleLimit))
        let trimmed = trimmingTrailingWhitespace(clipped)
        return ("\(trimmed)…", true, multiline)
    }

    private static func beforeItemList(_ value: String) -> String {
        let lines = value.components(separatedBy: "\n")
        if let at = lines.firstIndex(where: isItemListLine) {
            return lines[..<at]
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return lines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isItemListLine(_ line: String) -> Bool {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let first = trimmed.first else {
            return false
        }
        if first == "-" || first == "*" || first == "•" {
            let rest = trimmed.dropFirst()
            return rest.first?.isWhitespace == true
        }
        var index = trimmed.startIndex
        while index < trimmed.endIndex, trimmed[index].isNumber {
            index = trimmed.index(after: index)
        }
        guard index > trimmed.startIndex, index < trimmed.endIndex else {
            return false
        }
        let marker = trimmed[index]
        guard marker == "." || marker == ")" else {
            return false
        }
        let after = trimmed.index(after: index)
        return after < trimmed.endIndex && trimmed[after].isWhitespace
    }

    // MARK: - Row lines (D9)

    public static func listLine(
        mode: EpicMode,
        running: Int,
        done: Int,
        counted: Int,
        decisions: Int,
        hasBrief: Bool,
        hasOpenSession: Bool,
        repliedAt: Date?,
        now: Date,
        countsKnown: Bool = true
    ) -> String {
        switch mode {
        case .autopilot:
            if running > 0 || !countsKnown {
                var parts = [
                    "\(running) running",
                    "\(decisions) \(decisions == 1 ? "decision" : "decisions")",
                ]
                if let repliedAt {
                    let age = AgeFormatter.text(from: repliedAt, now: now)
                    parts.append("replied \(age) ago")
                }
                return parts.joined(separator: " · ")
            }
            return "0 running · \(done)/\(counted) done · idle"
        case .standard:
            return "\(running) running · \(hasOpenSession ? "co-pilot chat open" : "no chat yet")"
        case .paused:
            return hasBrief
                ? "paused · \(done)/\(counted) done"
                : "draft brief in chat before starting"
        }
    }

    public static func projectLine(
        status: String = "",
        running: Int,
        done: Int,
        counted: Int
    ) -> String {
        let tail = running > 0
            ? "\(running) running"
            : "\(done)/\(counted) features done"
        guard let status = trimmedNonEmpty(status) else {
            return tail
        }
        return "\(status) · \(tail)"
    }

    /// A decision row: number and key with the decision's first line, over its rationale
    /// (or the question when the rationale is empty).
    public static func decisionRow(_ row: EpicDecisionRow) -> CardText {
        let decision = row.decision
        let head = firstLineOf(decision.decision)
        let key = keyFromQuestion(decision.question)
        let lead = [key, head]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let title = lead.isEmpty ? row.label : "\(row.label) · \(lead)"
        let rationale = decision.rationale
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let question = decision.question
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return CardText(
            title: title,
            summary: rationale.isEmpty ? question : rationale
        )
    }

    /// The web rule: a question of the form `[KEY-1] category: question` names the key.
    private static func keyFromQuestion(_ question: String) -> String? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else {
            return nil
        }
        let inner = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
        guard let dash = inner.lastIndex(of: "-") else {
            return nil
        }
        let prefix = inner[..<dash]
        let suffix = inner[inner.index(after: dash)...]
        guard !prefix.isEmpty,
              !suffix.isEmpty,
              prefix.allSatisfy({ $0.isLetter || $0.isNumber }),
              suffix.allSatisfy(\.isNumber)
        else {
            return nil
        }
        return inner
    }

    private static func firstLineOf(_ value: String) -> String {
        let line = value.components(separatedBy: "\n").first ?? ""
        return line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Drafts (D8)

    public static func briefChangeText(key: String) -> String {
        "Update the North-Star Brief for \(key): "
    }

    public static func briefDraftText(key: String) -> String {
        "Draft a North-Star Brief for \(key) so we can enable Autopilot: "
    }

    public static func addDraftText(_ draft: String, _ addition: String) -> String {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return addition
        }
        if draft.contains(addition) {
            return draft
        }
        return "\(trimmingTrailingWhitespace(draft))\n\(addition)"
    }

    private static func trimmingTrailingWhitespace(_ text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex {
            let previous = text.index(before: end)
            if text[previous].isWhitespace {
                end = previous
            } else {
                break
            }
        }
        return String(text[..<end])
    }
}
