import XCTest
import ConductorCore

final class ConductorChatsCoreTests: XCTestCase {
    private func chatsJSON(_ refs: [(id: String, kind: String, open: Bool)]) -> String {
        let entries = refs.map { ref in
            """
            {
              "session_id": "\(ref.id)",
              "kind": "\(ref.kind)",
              "label": "\(ref.kind) label",
              "url": "https://conductor.example.test/chat/\(ref.id)",
              "open": \(ref.open ? "true" : "false")
            }
            """
        }.joined(separator: ",")
        return "{\"chats\": [\(entries)]}"
    }

    @MainActor
    private func makeCore(
        responses: [HTTPResponse]
    ) throws -> (ConductorChatsCore, StubTransport) {
        let transport = StubTransport(httpResponses: responses)
        let client = try testClient(transport: transport)
        let core = ConductorChatsCore(client: client)
        return (core, transport)
    }

    @MainActor
    func testLoadKeepsServerOrderAndComputesCloseConfirm() async throws {
        let withOpenMain = chatsJSON([
            (id: "c1", kind: "main", open: true),
            (id: "c2", kind: "project", open: true),
            (id: "c3", kind: "decision", open: false),
        ])
        let withoutOpenMain = chatsJSON([
            (id: "c1", kind: "main", open: false),
            (id: "c2", kind: "project", open: true),
            (id: "c3", kind: "decision", open: true),
        ])
        let (core, _) = try makeCore(responses: [
            jsonResponse(200, withOpenMain),
            jsonResponse(200, withoutOpenMain),
        ])

        await core.load()
        XCTAssertEqual(core.state.chats.map(\.sessionId), ["c1", "c2", "c3"])
        XCTAssertEqual(core.state.chats.map(\.kind), ["main", "project", "decision"])
        XCTAssertTrue(core.state.needsCloseConfirm)
        XCTAssertTrue(core.needsCloseConfirm)

        await core.load()
        XCTAssertEqual(core.state.chats.map(\.sessionId), ["c1", "c2", "c3"])
        XCTAssertFalse(core.state.needsCloseConfirm)
        XCTAssertFalse(core.needsCloseConfirm)
    }

    @MainActor
    func testStartNewMainChatReturnsIdAndReloadsList() async throws {
        let refreshed = chatsJSON([
            (id: "S-new", kind: "main", open: true)
        ])
        let (core, transport) = try makeCore(responses: [
            jsonResponse(201, "{\"id\": \"S-new\", \"status\": \"open\"}"),
            jsonResponse(200, refreshed),
        ])

        let id = await core.startNewMainChat()
        XCTAssertEqual(id, "S-new")
        XCTAssertEqual(core.state.chats.map(\.sessionId), ["S-new"])
        XCTAssertNil(core.state.error)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/all/sessions"
        )
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/chats"
        )
    }

    @MainActor
    func testStartNewMainChatTurnInProgressReturnsNilWithMessage() async throws {
        let (core, transport) = try makeCore(responses: [
            jsonResponse(
                409,
                "{\"detail\": {\"code\": \"turn_in_progress\", \"message\": \"turn running\"}}"
            )
        ])

        let id = await core.startNewMainChat()
        XCTAssertNil(id)
        XCTAssertEqual(
            core.state.error,
            "Conductor is still answering. Try again when it finishes."
        )
        XCTAssertEqual(transport.requests.count, 1)
    }

    @MainActor
    func testStartNewMainChatSetsStartingWhileRunningAndClearsAfter() async throws {
        let (core, _) = try makeCore(responses: [
            jsonResponse(201, "{\"id\": \"S-new\", \"status\": \"open\"}"),
            jsonResponse(200, chatsJSON([(id: "S-new", kind: "main", open: true)])),
        ])
        var seen: [Bool] = []
        core.onChange = { seen.append($0.isStarting) }

        _ = await core.startNewMainChat()

        XCTAssertTrue(seen.contains(true))
        XCTAssertFalse(core.state.isStarting)
    }

    @MainActor
    func testStartNewMainChatIgnoresSecondCallWhileFirstIsInFlight() async throws {
        let transport = ControlledTransport()
        let core = ConductorChatsCore(client: try testClient(transport: transport))

        let first = Task { @MainActor in await core.startNewMainChat() }
        _ = await transport.waitForRequestCount(1)

        let second = await core.startNewMainChat()
        XCTAssertNil(second)
        XCTAssertEqual(transport.requests.count, 1)

        transport.respondJSON(at: 0, status: 201, "{\"id\": \"S-new\", \"status\": \"open\"}")
        _ = await transport.waitForRequestCount(2)
        transport.respondJSON(at: 1, chatsJSON([(id: "S-new", kind: "main", open: true)]))
        let id = await first.value
        XCTAssertEqual(id, "S-new")
        XCTAssertEqual(transport.requests.count, 2)
    }
}
