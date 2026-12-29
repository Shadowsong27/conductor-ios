import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class CodingTestPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]

    func integer(forKey key: String) -> Int {
        values[key] as? Int ?? 0
    }

    func string(forKey key: String) -> String? {
        values[key] as? String
    }

    func object(forKey key: String) -> Any? {
        values[key]
    }

    func set(_ value: Any?, forKey key: String) {
        if let value {
            values[key] = value
        } else {
            values.removeValue(forKey: key)
        }
    }
}

final class CodingChatsCoreTests: XCTestCase {
    private func summaryJSON(
        id: String,
        status: String = "idle",
        lastTurnAt: String? = nil
    ) -> String {
        let last = lastTurnAt.map { "\"\($0)\"" } ?? "null"
        return """
        {
          "id": "\(id)",
          "label": "\(id)",
          "harness": "claude",
          "model": "m-claude",
          "effort": "medium",
          "mode": "build",
          "cwd": "/work/\(id)",
          "status": "\(status)",
          "last_turn_at": \(last),
          "created_at": "2026-12-26T03:00:00+00:00",
          "active_turn": null
        }
        """
    }

    private func listJSON(_ entries: [String]) -> String {
        "{\"chats\": [\(entries.joined(separator: ","))]}"
    }

    private func bodyObject(of request: URLRequest) throws -> [String: Any] {
        let body = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @MainActor
    func testFirstLoadMarksChatsAndLaterReplyCountsOnlyIdleChats() async throws {
        let store = CodingTestPreferenceStore()
        let firstList = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T03:00:00+00:00"),
            summaryJSON(id: "c2", status: "running", lastTurnAt: "2026-12-26T03:00:00+00:00"),
        ])
        let secondList = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T04:00:00+00:00"),
            summaryJSON(id: "c2", status: "running", lastTurnAt: "2026-12-26T04:00:00+00:00"),
        ])
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, firstList),
            jsonResponse(200, secondList),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )

        await core.load()
        XCTAssertEqual(core.state.unseenCount, 0)
        let firstMarks = try XCTUnwrap(
            store.object(forKey: CodingChatsCore.seenKey) as? [String: String]
        )
        XCTAssertEqual(Set(firstMarks.keys), ["c1", "c2"])

        await core.load()
        XCTAssertEqual(core.state.unseenCount, 1)
        XCTAssertEqual(core.state.unseenIDs, ["c1"])
        XCTAssertEqual(core.state.chats.count, 2)
    }

    @MainActor
    func testMarkSeenClearsUnseenAndPersistsForNewCore() async throws {
        let store = CodingTestPreferenceStore()
        let baseline = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T03:00:00+00:00")
        ])
        let newer = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T04:00:00+00:00")
        ])
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, baseline),
            jsonResponse(200, newer),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )
        await core.load()
        await core.load()
        XCTAssertEqual(core.state.unseenCount, 1)

        let newerDate = try XCTUnwrap(
            ConductorJSON.parseDate("2026-12-26T05:00:00+00:00")
        )
        core.markSeen(id: "c1", lastTurnAt: newerDate)
        XCTAssertEqual(core.state.unseenCount, 0)
        XCTAssertTrue(core.state.unseenIDs.isEmpty)

        let secondTransport = StubTransport(httpResponses: [
            jsonResponse(200, newer)
        ])
        let secondCore = CodingChatsCore(
            client: try testClient(transport: secondTransport),
            preferences: store
        )
        await secondCore.load()
        XCTAssertEqual(secondCore.state.unseenCount, 0)
        XCTAssertEqual(secondCore.state.chats.count, 1)

        let olderDate = try XCTUnwrap(
            ConductorJSON.parseDate("2026-12-26T02:00:00+00:00")
        )
        core.markSeen(id: "c1", lastTurnAt: olderDate)
        let marksAfterOlderMark = try XCTUnwrap(
            store.object(forKey: CodingChatsCore.seenKey) as? [String: String]
        )
        XCTAssertEqual(
            marksAfterOlderMark["c1"],
            ConductorJSON.formatDate(newerDate)
        )
        XCTAssertEqual(core.state.unseenCount, 0)

        let fractionalStore = CodingTestPreferenceStore()
        let baselineList = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T03:00:00+00:00")
        ])
        let fractionalList = listJSON([
            summaryJSON(id: "c1", status: "idle", lastTurnAt: "2026-12-26T03:00:00.123123+00:00")
        ])
        let fractionalTransport = StubTransport(httpResponses: [
            jsonResponse(200, baselineList),
            jsonResponse(200, fractionalList),
            jsonResponse(200, fractionalList),
        ])
        let fractionalCore = CodingChatsCore(
            client: try testClient(transport: fractionalTransport),
            preferences: fractionalStore
        )
        await fractionalCore.load()
        await fractionalCore.load()
        XCTAssertEqual(fractionalCore.state.unseenCount, 1)

        let fractionalDate = try XCTUnwrap(
            ConductorJSON.parseDate("2026-12-26T03:00:00.123123+00:00")
        )
        fractionalCore.markSeen(id: "c1", lastTurnAt: fractionalDate)
        XCTAssertEqual(fractionalCore.state.unseenCount, 0)

        let fractionalSecondTransport = StubTransport(httpResponses: [
            jsonResponse(200, fractionalList)
        ])
        let fractionalSecondCore = CodingChatsCore(
            client: try testClient(transport: fractionalSecondTransport),
            preferences: fractionalStore
        )
        await fractionalSecondCore.load()
        XCTAssertEqual(fractionalSecondCore.state.unseenCount, 0)
    }

    @MainActor
    func testDetachIgnoresInFlightLoadAndStopsSeenMarks() async throws {
        let store = CodingTestPreferenceStore()
        let transport = ControlledTransport()
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        core.detach()

        var changes: [CodingChatsCore.State] = []
        core.onChange = { changes.append($0) }
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            listJSON([
                summaryJSON(id: "stale", lastTurnAt: "2026-12-26T03:00:00+00:00")
            ])
        ))
        await loadTask.value

        XCTAssertTrue(changes.isEmpty)
        XCTAssertTrue(core.state.chats.isEmpty)
        XCTAssertNil(store.object(forKey: CodingChatsCore.seenKey))

        let detachedTransport = StubTransport(responses: [])
        let detachedCore = CodingChatsCore(
            client: try testClient(transport: detachedTransport),
            preferences: store
        )
        detachedCore.detach()
        await detachedCore.load()
        XCTAssertTrue(detachedTransport.requests.isEmpty)
        XCTAssertTrue(detachedCore.state.chats.isEmpty)

        let newerDate = try XCTUnwrap(
            ConductorJSON.parseDate("2026-12-26T04:00:00+00:00")
        )
        core.markSeen(id: "stale", lastTurnAt: newerDate)
        XCTAssertNil(store.object(forKey: CodingChatsCore.seenKey))
    }

    @MainActor
    func testLoadPrunesSeenEntriesForChatsNoLongerListed() async throws {
        let store = CodingTestPreferenceStore()
        let both = listJSON([
            summaryJSON(id: "c1", lastTurnAt: "2026-12-26T03:00:00+00:00"),
            summaryJSON(id: "c2", lastTurnAt: "2026-12-26T03:00:00+00:00"),
        ])
        let onlyFirst = listJSON([
            summaryJSON(id: "c1", lastTurnAt: "2026-12-26T03:00:00+00:00")
        ])
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, both),
            jsonResponse(200, onlyFirst),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )
        await core.load()
        await core.load()

        let marks = try XCTUnwrap(
            store.object(forKey: CodingChatsCore.seenKey) as? [String: String]
        )
        XCTAssertEqual(Set(marks.keys), ["c1"])
    }

    @MainActor
    func testLoadReposSortsAndRecordsError() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, Fixtures.trackerReposJSON),
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: CodingTestPreferenceStore()
        )

        await core.loadRepos()
        XCTAssertEqual(core.state.repos.map(\.id), ["repo-a", "repo-z"])
        XCTAssertNil(core.state.reposError)
        XCTAssertNil(core.state.error)
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/repos"
        )

        await core.load()
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        await core.loadRepos()
        XCTAssertTrue(core.state.repos.isEmpty)
        XCTAssertEqual(core.state.reposError, "Server error 500: bad.")
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
    }

    @MainActor
    func testLoadOptionsRetriesAfterFailureAndMissingChat() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
            jsonResponse(
                404,
                "{\"detail\": {\"code\": \"coding_chat_not_found\", \"reason\": \"missing\"}}"
            ),
            jsonResponse(200, Fixtures.codingChatViewJSON),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: CodingTestPreferenceStore()
        )

        await core.loadOptions(chatId: "c1")
        XCTAssertNil(core.state.options)
        await core.loadOptions(chatId: "c1")
        XCTAssertNil(core.state.options)
        await core.loadOptions(chatId: "c1")
        XCTAssertEqual(core.state.options?.harnesses.count, 3)
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1"
        )
    }

    @MainActor
    func testLoadOptionsForceRefreshReplacesOptionsAndKeepsPreviousOnFailure() async throws {
        func optionsJSON(_ model: String) -> String {
            """
            {
              "harnesses": [
                {
                  "harness": "claude",
                  "chat_ready": true,
                  "models": [{"model": "\(model)", "efforts": ["low"]}]
                }
              ],
              "models": ["\(model)"],
              "efforts": ["low"]
            }
            """
        }

        func chatView(options: String) -> String {
            """
            {
              "id": "c1",
              "harness": "claude",
              "model": "m-claude",
              "effort": "low",
              "mode": "build",
              "cwd": "/work/c1",
              "status": "idle",
              "options": \(options)
            }
            """
        }

        let transport = StubTransport(httpResponses: [
            jsonResponse(200, chatView(options: optionsJSON("m-old"))),
            jsonResponse(200, chatView(options: optionsJSON("m-new"))),
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: CodingTestPreferenceStore()
        )

        await core.loadOptions(chatId: "c1")
        XCTAssertEqual(
            core.state.options?.option(for: .claude)?.models.map(\.model),
            ["m-old"]
        )

        await core.loadOptions(chatId: "c1")
        XCTAssertEqual(transport.requests.count, 1)

        await core.loadOptions(chatId: "c1", forceRefresh: true)
        XCTAssertEqual(
            core.state.options?.option(for: .claude)?.models.map(\.model),
            ["m-new"]
        )
        XCTAssertEqual(transport.requests.count, 2)

        await core.loadOptions(chatId: "c1", forceRefresh: true)
        XCTAssertEqual(
            core.state.options?.option(for: .claude)?.models.map(\.model),
            ["m-new"]
        )
        XCTAssertEqual(transport.requests.count, 3)
    }

    @MainActor
    func testCreateReturnsAndListsChatAndCloseReloadsClosed() async throws {
        let store = CodingTestPreferenceStore()
        let created = summaryJSON(id: "c-new", status: "idle")
        let closed = summaryJSON(id: "c-new", status: "closed")
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, listJSON([])),
            jsonResponse(201, created),
            jsonResponse(200, listJSON([created])),
            jsonResponse(200, closed),
            jsonResponse(200, listJSON([closed])),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )
        await core.load()
        XCTAssertTrue(core.state.chats.isEmpty)

        let request = CodingChatCreate(
            label: "new",
            harness: .claude,
            cwd: "/work/new"
        )
        let result = await core.create(request)
        XCTAssertEqual(result?.id, "c-new")
        XCTAssertEqual(core.state.chats.map(\.id), ["c-new"])
        XCTAssertEqual(transport.requests[1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats"
        )
        let createBody = try bodyObject(of: transport.requests[1])
        XCTAssertEqual(createBody["harness"] as? String, "claude")
        XCTAssertEqual(createBody["cwd"] as? String, "/work/new")
        XCTAssertEqual(createBody["label"] as? String, "new")

        let closedOK = await core.close(id: "c-new")
        XCTAssertTrue(closedOK)
        XCTAssertEqual(core.state.chats.first?.status, .closed)
        XCTAssertEqual(transport.requests[3].httpMethod, "DELETE")
        XCTAssertEqual(
            transport.requests[3].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c-new"
        )

        let refusalTransport = StubTransport(httpResponses: [
            jsonResponse(
                422,
                "{\"detail\": {\"code\": \"bad_harness\", \"message\": \"harness must be one of claude\"}}"
            )
        ])
        let refusalCore = CodingChatsCore(
            client: try testClient(transport: refusalTransport),
            preferences: CodingTestPreferenceStore()
        )
        let refused = await refusalCore.create(
            CodingChatCreate(harness: .claude, cwd: "/work/new")
        )
        XCTAssertNil(refused)
        XCTAssertEqual(
            refusalCore.state.error,
            "Server error 422: harness must be one of claude."
        )

        let transportFailure = StubTransport(responses: [
            .failure(URLError(.timedOut)),
            .success(jsonResponse(200, listJSON([created]))),
        ])
        let transportCore = CodingChatsCore(
            client: try testClient(transport: transportFailure),
            preferences: CodingTestPreferenceStore()
        )
        let transportRefused = await transportCore.create(
            CodingChatCreate(harness: .claude, repoId: "repo-1")
        )
        XCTAssertNil(transportRefused)
        XCTAssertEqual(transportCore.state.chats.map(\.id), ["c-new"])
        XCTAssertEqual(
            transportCore.state.error,
            "Cannot reach this server. Check the address and your connection."
        )
        XCTAssertEqual(transportFailure.requests.count, 2)
        XCTAssertEqual(transportFailure.requests[1].httpMethod, "GET")
        XCTAssertEqual(
            transportFailure.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats"
        )
    }

    @MainActor
    func testCreateWithResumeSessionIdRecordsResumedIDsAndPrunesOnLoad() async throws {
        let store = CodingTestPreferenceStore()
        let created = summaryJSON(id: "c-resumed", status: "idle")
        let transport = StubTransport(httpResponses: [
            jsonResponse(201, created),
            jsonResponse(200, listJSON([created])),
        ])
        let core = CodingChatsCore(
            client: try testClient(transport: transport),
            preferences: store
        )
        let request = CodingChatCreate(
            harness: .claude,
            cwd: "/work/resumed",
            resumeSessionId: "11111111-1111-1111-1111-111111111111"
        )
        let result = await core.create(request)
        XCTAssertEqual(result?.id, "c-resumed")
        XCTAssertEqual(core.state.resumedIDs, ["c-resumed"])
        XCTAssertEqual(
            store.object(forKey: CodingChatsCore.resumedKey) as? [String],
            ["c-resumed"]
        )

        let secondTransport = StubTransport(httpResponses: [
            jsonResponse(200, listJSON([])),
        ])
        let secondCore = CodingChatsCore(
            client: try testClient(transport: secondTransport),
            preferences: store
        )
        XCTAssertEqual(secondCore.state.resumedIDs, ["c-resumed"])
        await secondCore.load()
        XCTAssertTrue(secondCore.state.resumedIDs.isEmpty)
        XCTAssertEqual(
            store.object(forKey: CodingChatsCore.resumedKey) as? [String],
            []
        )

        let plainStore = CodingTestPreferenceStore()
        let plain = summaryJSON(id: "c-plain", status: "idle")
        let plainTransport = StubTransport(httpResponses: [
            jsonResponse(201, plain),
            jsonResponse(200, listJSON([plain])),
        ])
        let plainCore = CodingChatsCore(
            client: try testClient(transport: plainTransport),
            preferences: plainStore
        )
        let plainResult = await plainCore.create(
            CodingChatCreate(harness: .claude, cwd: "/work/plain")
        )
        XCTAssertEqual(plainResult?.id, "c-plain")
        XCTAssertTrue(plainCore.state.resumedIDs.isEmpty)
        XCTAssertNil(plainStore.object(forKey: CodingChatsCore.resumedKey))
    }
}
