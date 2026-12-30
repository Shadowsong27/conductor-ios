import XCTest
import ConductorCore

final class ChatModelChoicesTests: XCTestCase {
    private func option(
        _ harness: CodingHarness,
        ready: Bool,
        models: [(String, [String])]
    ) -> CodingHarnessOption {
        CodingHarnessOption(
            harness: harness,
            chatReady: ready,
            models: models.map { CodingModelOption(model: $0.0, efforts: $0.1) }
        )
    }

    private var options: CodingChatOptions {
        CodingChatOptions(harnesses: [
            option(.claude, ready: true, models: [("opus", ["low", "high"])]),
            option(.codex, ready: true, models: [("gpt", ["medium"])]),
            option(.agy, ready: false, models: [("gemini", ["low"])]),
            option(CodingHarness(rawValue: "idle"), ready: true, models: []),
        ])
    }

    func testEpicGroupsKeepReadyHarnessesInServerOrderAndAppendNotReadyPick() {
        XCTAssertEqual(
            ChatModelChoices.epicGroups(options: options, pickHarness: "claude").map(\.harness),
            [.claude, .codex]
        )
        XCTAssertEqual(
            ChatModelChoices.epicGroups(options: options, pickHarness: "agy").map(\.harness),
            [.claude, .codex, .agy]
        )
        XCTAssertEqual(
            ChatModelChoices.epicGroups(options: options, pickHarness: nil).map(\.harness),
            [.claude, .codex]
        )
        XCTAssertEqual(
            ChatModelChoices.epicGroups(options: options, pickHarness: "unknown").map(\.harness),
            [.claude, .codex]
        )
        XCTAssertEqual(ChatModelChoices.epicGroups(options: nil, pickHarness: "agy"), [])
    }

    func testEffortsListTheNamedModelsEffortsOrEmptyForUnknownChoices() {
        XCTAssertEqual(
            ChatModelChoices.efforts(options: options, harness: .claude, model: "opus"),
            ["low", "high"]
        )
        XCTAssertEqual(ChatModelChoices.efforts(options: options, harness: .claude, model: "gpt"), [])
        XCTAssertEqual(ChatModelChoices.efforts(options: options, harness: .agy, model: "gemini"), ["low"])
        XCTAssertEqual(ChatModelChoices.efforts(options: options, harness: .codex, model: "missing"), [])
        XCTAssertEqual(ChatModelChoices.efforts(options: nil, harness: .claude, model: "opus"), [])
    }
}
