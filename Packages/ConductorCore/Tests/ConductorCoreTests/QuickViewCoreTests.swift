import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A clock the test moves by hand. `sleep` returns only when `advance` passes its deadline.
final class ManualClock: PollClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    private var waiters: [(deadline: Date, continuation: CheckedContinuation<Void, Error>)] = []

    init(start: Date) {
        current = start
    }

    var pendingSleepers: Int {
        lock.lock()
        defer { lock.unlock() }
        return waiters.count
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func sleep(seconds: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            waiters.append((current.addingTimeInterval(seconds), continuation))
            lock.unlock()
        }
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        let ready = waiters.filter { $0.deadline <= current }
        waiters.removeAll { $0.deadline <= current }
        lock.unlock()
        for waiter in ready {
            waiter.continuation.resume()
        }
    }
}

final class CallCounter: @unchecked Sendable {
    var value = 0
}

final class QuickViewCoreTests: XCTestCase {
    private let decisionsJSON = """
    {"decisions": [
      {"id": "d1", "kind": "approval", "card_kind": "decision", "epic": {"id": "e1", "title": "Epic e1"},
       "options": [{"id": "o1", "label": "Approve", "consequences": []}, {"id": "o2", "label": "Deny", "consequences": []}],
       "recommendation": {"option_id": "o1", "why": "safe"}},
      {"id": "d2", "kind": "approval", "card_kind": "decision", "epic": {"id": "e2", "title": "Epic e2"},
       "options": [{"id": "o1", "label": "Approve", "consequences": []}],
       "recommendation": {"option_id": "o1", "why": "safe"}}
    ]}
    """

    private let answerPath = "/api/v1/conductor/desk/decisions/d1/answer"

    @MainActor
    private func makeFixture(
        answerResponse: HTTPResponse = jsonResponse(200, "{}"),
        onAnswered: (() -> Void)? = nil
    ) throws -> (QuickViewCore, EpicDecisionCountStore, PathRoutingTransport, ManualClock) {
        let transport = PathRoutingTransport(routes: [
            "/api/v1/conductor/desk/decisions": jsonResponse(200, decisionsJSON),
            "/api/v1/conductor/desk/foreground": jsonResponse(200, "{\"foreground\": []}"),
            answerPath: answerResponse,
            "/api/v1/conductor/desk/decisions/d2/answer": jsonResponse(200, "{}"),
        ])
        let client = try testClient(transport: transport)
        let store = EpicDecisionCountStore(client: client)
        let clock = ManualClock(start: Date(timeIntervalSince1970: 1_000))
        let core = QuickViewCore(
            client: client,
            store: store,
            clock: clock,
            onAnswered: onAnswered
        )
        return (core, store, transport, clock)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTFail("condition was not met in time")
    }

    private func answerPosts(_ transport: PathRoutingTransport) -> [URLRequest] {
        transport.requests.filter { $0.url?.path == answerPath }
    }

    @MainActor
    func testStackOpenDrillBackAndClose() throws {
        let (core, _, _, _) = try makeFixture()

        core.open(.inbox(epicId: "e1"))
        core.drill(.desk(decisionId: "d1"))
        core.drill(.desk(decisionId: "d1"))
        XCTAssertEqual(core.state.stack.count, 2)
        XCTAssertTrue(core.canGoBack)

        core.drill(.ticket(QuickViewTicket(level: .task, id: "t1", key: "HARN-20", title: "Task")))
        core.back()
        XCTAssertEqual(core.state.stack.last, .desk(decisionId: "d1"))

        core.back()
        core.back()
        XCTAssertEqual(core.state.stack, [.inbox(epicId: "e1")])
        XCTAssertFalse(core.canGoBack)

        core.close()
        XCTAssertEqual(core.state.stack, [])
    }

    @MainActor
    func testSendHoldsAnswerAndUndoRestoresDraftAndCount() async throws {
        let (core, store, transport, clock) = try makeFixture()
        await store.refresh()
        XCTAssertEqual(store.count(for: "e1"), 1)

        core.open(.desk(decisionId: "d1"))
        XCTAssertEqual(core.state.drafts["d1"]?.picked, "o1")

        await core.send()
        XCTAssertEqual(core.state.pending?.expiresAt, clock.now().addingTimeInterval(5))
        XCTAssertNil(store.badgeText(for: "e1"))
        XCTAssertEqual(answerPosts(transport).count, 0)

        core.undo()
        XCTAssertNil(core.state.pending)
        XCTAssertEqual(store.count(for: "e1"), 1)
        XCTAssertEqual(core.state.drafts["d1"]?.picked, "o1")
        XCTAssertEqual(answerPosts(transport).count, 0)
    }

    @MainActor
    func testHeldAnswerPostsWhenWindowEndsAndUndoIsNoOpAfter() async throws {
        let counter = CallCounter()
        let (core, store, transport, clock) = try makeFixture(onAnswered: { counter.value += 1 })
        await store.refresh()
        core.open(.desk(decisionId: "d1"))
        await core.send()
        try await waitUntil { clock.pendingSleepers == 1 }

        clock.advance(by: QuickViewCore.undoWindow)
        try await waitUntil { core.state.answeredVersion == 1 }

        let posts = answerPosts(transport)
        XCTAssertEqual(posts.count, 1)
        let body = try XCTUnwrap(posts.first?.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(object["option_id"] as? String, "o1")
        XCTAssertEqual(counter.value, 1)

        core.undo()
        XCTAssertEqual(core.state.answeredVersion, 1)
        XCTAssertEqual(answerPosts(transport).count, 1)
    }

    @MainActor
    func testFailedPostUnhidesDecisionAndSetsError() async throws {
        let (core, store, _, clock) = try makeFixture(
            answerResponse: jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"down\"}}")
        )
        await store.refresh()
        core.open(.desk(decisionId: "d1"))
        await core.send()
        try await waitUntil { clock.pendingSleepers == 1 }

        clock.advance(by: QuickViewCore.undoWindow)
        try await waitUntil { core.state.error != nil }

        XCTAssertEqual(store.count(for: "e1"), 1)
        XCTAssertEqual(core.state.answeredVersion, 0)
    }

    @MainActor
    func testAlreadyAnsweredCountsAsAnswered() async throws {
        let counter = CallCounter()
        let (core, store, _, clock) = try makeFixture(
            answerResponse: jsonResponse(409, "{\"detail\": {\"code\": \"group_answered\", \"message\": \"m\"}}"),
            onAnswered: { counter.value += 1 }
        )
        await store.refresh()
        core.open(.desk(decisionId: "d1"))
        await core.send()
        try await waitUntil { clock.pendingSleepers == 1 }

        clock.advance(by: QuickViewCore.undoWindow)
        try await waitUntil { core.state.answeredVersion == 1 }

        XCTAssertEqual(counter.value, 1)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testSecondSendPostsEarlierAnswerAtOnce() async throws {
        let (core, store, transport, clock) = try makeFixture()
        await store.refresh()
        core.open(.desk(decisionId: "d1"))
        await core.send()
        try await waitUntil { clock.pendingSleepers == 1 }

        core.open(.desk(decisionId: "d2"))
        await core.send()

        XCTAssertEqual(answerPosts(transport).count, 1)
        XCTAssertEqual(core.state.pending?.decisionId, "d2")
    }
}
