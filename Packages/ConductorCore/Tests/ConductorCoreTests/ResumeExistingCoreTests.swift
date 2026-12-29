import XCTest
import ConductorCore

final class ResumeExistingCoreTests: XCTestCase {
    private func sessionJSON(
        id: String,
        harness: String,
        title: String,
        cwd: String? = "/srv/x",
        updated: String = "2026-12-26T03:00:00Z",
        inHerdr: Bool = false,
        codingChatId: String? = nil
    ) -> String {
        let cwdValue = cwd.map { "\"\($0)\"" } ?? "null"
        let chatValue = codingChatId.map { "\"\($0)\"" } ?? "null"
        return """
        {
          "session_id": "\(id)",
          "harness": "\(harness)",
          "title": "\(title)",
          "cwd": \(cwdValue),
          "updated_at": "\(updated)",
          "in_herdr": \(inHerdr ? "true" : "false"),
          "coding_chat_id": \(chatValue)
        }
        """
    }

    private func listJSON(_ entries: [String]) -> String {
        "{\"sessions\": [\(entries.joined(separator: ","))]}"
    }

    @MainActor
    func testLoadSelectsFirstVisibleAndFiltersByHarnessAndQuery() async throws {
        let first = "11111111-1111-1111-1111-111111111111"
        let second = "22222222-2222-2222-2222-222222222222"
        let third = "33333333-3333-3333-3333-333333333333"
        let fourth = "44444444-4444-4444-4444-444444444444"
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, listJSON([
                sessionJSON(id: first, harness: "codex", title: "Refresh shared HUD chrome", cwd: "/srv/hexline", updated: "2026-12-26T04:00:00Z"),
                sessionJSON(id: second, harness: "agy", title: "Debug Conductor chat session 3", cwd: "/srv/agentic-conductor", updated: "2026-12-26T03:00:00Z"),
                sessionJSON(id: third, harness: "claude", title: "hl-stacks-rc", cwd: "/srv/hl-stacks", updated: "2026-12-26T02:00:00Z"),
                sessionJSON(id: fourth, harness: "codex", title: "Autopilot HARN-4548", cwd: "/srv/agentic-conductor", updated: "2026-12-26T01:00:00Z"),
            ]))
        ])
        let core = ResumeExistingCore(client: try testClient(transport: transport))
        await core.load()

        XCTAssertEqual(core.visible.map(\.sessionId), [first, second, third, fourth])
        XCTAssertEqual(core.state.selection, first)
        XCTAssertEqual(core.selectedSession?.sessionId, first)

        core.setHarnessFilter(.codex)
        XCTAssertEqual(core.visible.map(\.sessionId), [first, fourth])
        XCTAssertEqual(core.state.selection, first)

        core.setHarnessFilter(.agy)
        XCTAssertEqual(core.visible.map(\.sessionId), [second])
        XCTAssertEqual(core.state.selection, second)

        core.setHarnessFilter(.all)
        core.setQuery("hud")
        XCTAssertEqual(core.visible.map(\.sessionId), [first])
        XCTAssertEqual(core.state.selection, first)

        core.setQuery("33333333")
        XCTAssertEqual(core.visible.map(\.sessionId), [third])
        XCTAssertEqual(core.state.selection, third)

        core.setQuery("agentic-conductor")
        XCTAssertEqual(core.visible.map(\.sessionId), [second, fourth])
        XCTAssertEqual(core.state.selection, second)
    }

    @MainActor
    func testResumeTargetForSelectedRowUsesExistingChatOrCreateOrNil() async throws {
        let withChat = "11111111-1111-1111-1111-111111111111"
        let plain = "22222222-2222-2222-2222-222222222222"
        let noFolder = "33333333-3333-3333-3333-333333333333"
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, listJSON([
                sessionJSON(id: withChat, harness: "agy", title: "Has chat", cwd: "/srv/a", codingChatId: "chat-99"),
                sessionJSON(id: plain, harness: "codex", title: "No chat", cwd: "/srv/b"),
                sessionJSON(id: noFolder, harness: "claude", title: "No folder", cwd: nil),
            ]))
        ])
        let core = ResumeExistingCore(client: try testClient(transport: transport))
        await core.load()

        XCTAssertEqual(core.state.selection, withChat)
        XCTAssertEqual(core.resumeTarget, .openExisting(chatId: "chat-99"))

        core.select(plain)
        XCTAssertEqual(
            core.resumeTarget,
            .create(
                CodingChatCreate(
                    harness: .codex,
                    cwd: "/srv/b",
                    resumeSessionId: plain
                )
            )
        )
        XCTAssertEqual(core.buttonText, "Resume in Coding Chat")

        core.select(noFolder)
        XCTAssertNil(core.resumeTarget)
        XCTAssertEqual(core.buttonText, "Resume in Coding Chat")
    }

    @MainActor
    func testPastedIDNeedsHarnessAndFolderAndUsesFirst14CharsInButton() async throws {
        let uuid = "11111111-1111-1111-1111-111111111111"
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, listJSON([]))
        ])
        let core = ResumeExistingCore(client: try testClient(transport: transport))
        await core.load()

        core.setQuery(uuid)
        XCTAssertEqual(core.pastedSessionId, uuid)
        XCTAssertNil(core.resumeTarget)
        XCTAssertEqual(core.buttonText, "Resume ID \"\(String(uuid.prefix(14)))\"")

        core.setHarnessFilter(.claude)
        XCTAssertNil(core.resumeTarget)

        core.setFolder("/srv/x")
        XCTAssertEqual(
            core.resumeTarget,
            .create(
                CodingChatCreate(
                    harness: .claude,
                    cwd: "/srv/x",
                    resumeSessionId: uuid
                )
            )
        )
        XCTAssertEqual(core.buttonText, "Resume ID \"\(String(uuid.prefix(14)))\"")

        core.setQuery("not-a-uuid")
        XCTAssertNil(core.pastedSessionId)
        XCTAssertNil(core.resumeTarget)
        XCTAssertEqual(core.buttonText, "Resume in Coding Chat")
    }

    @MainActor
    func testLoadMaps404ToUnsupportedLineAndOtherErrorsToServerText() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(404, "{\"detail\": {\"code\": \"not_found\", \"message\": \"missing\"}}"),
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
        ])
        let core = ResumeExistingCore(client: try testClient(transport: transport))

        await core.load()
        XCTAssertEqual(core.state.error, "This server cannot list host sessions yet.")
        XCTAssertTrue(core.state.hasLoaded)
        XCTAssertFalse(core.state.isLoading)

        await core.load()
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        XCTAssertTrue(core.state.hasLoaded)
        XCTAssertFalse(core.state.isLoading)
    }
}
