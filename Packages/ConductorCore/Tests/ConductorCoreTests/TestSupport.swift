import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

enum StubError: Error, Sendable {
    case exhausted
}

final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [Result<HTTPResponse, any Error>]
    private var recorded: [URLRequest] = []

    init(responses: [Result<HTTPResponse, any Error>]) {
        self.responses = responses
    }

    convenience init(httpResponses: [HTTPResponse]) {
        self.init(responses: httpResponses.map { .success($0) })
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let next: Result<HTTPResponse, any Error>? = {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(request)
            guard !responses.isEmpty else { return nil }
            return responses.removeFirst()
        }()
        guard let next else {
            throw StubError.exhausted
        }
        switch next {
        case .success(let response):
            return response
        case .failure(let error):
            throw error
        }
    }
}

func jsonResponse(
    _ status: Int,
    _ json: String,
    headers: [String: String] = [:]
) -> HTTPResponse {
    HTTPResponse(statusCode: status, headers: headers, body: Data(json.utf8))
}

final class ControlledTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private var pending: [Int: CheckedContinuation<HTTPResponse, any Error>] = [:]
    private var countWaiters: [(count: Int, continuation: CheckedContinuation<[URLRequest], Never>)] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        try await withCheckedThrowingContinuation { continuation in
            var readyWaiters: [CheckedContinuation<[URLRequest], Never>] = []
            var snapshot: [URLRequest] = []
            lock.lock()
            let index = recorded.count
            recorded.append(request)
            pending[index] = continuation
            snapshot = recorded
            var remaining: [(count: Int, continuation: CheckedContinuation<[URLRequest], Never>)] = []
            for waiter in countWaiters {
                if recorded.count >= waiter.count {
                    readyWaiters.append(waiter.continuation)
                } else {
                    remaining.append(waiter)
                }
            }
            countWaiters = remaining
            lock.unlock()
            for waiter in readyWaiters {
                waiter.resume(returning: snapshot)
            }
        }
    }

    func waitForRequestCount(_ count: Int) async -> [URLRequest] {
        await withCheckedContinuation { continuation in
            lock.lock()
            if recorded.count >= count {
                let snapshot = recorded
                lock.unlock()
                continuation.resume(returning: snapshot)
            } else {
                countWaiters.append((count, continuation))
                lock.unlock()
            }
        }
    }

    @discardableResult
    func respond(at index: Int, with response: HTTPResponse) -> Bool {
        guard let continuation = takePending(at: index) else {
            return false
        }
        continuation.resume(returning: response)
        return true
    }

    @discardableResult
    func respondJSON(at index: Int, status: Int = 200, _ json: String) -> Bool {
        respond(at: index, with: jsonResponse(status, json))
    }

    @discardableResult
    func fail(at index: Int, with error: any Error) -> Bool {
        guard let continuation = takePending(at: index) else {
            return false
        }
        continuation.resume(throwing: error)
        return true
    }

    private func takePending(at index: Int) -> CheckedContinuation<HTTPResponse, any Error>? {
        lock.lock()
        defer { lock.unlock() }
        return pending.removeValue(forKey: index)
    }
}

enum StubStoreError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "fixture keychain failure"
    }
}

final class FlakyCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var loadCount = 0
    private let failuresBeforeSuccess: Int
    private var credentials: ServerCredentials?

    init(failuresBeforeSuccess: Int, credentials: ServerCredentials?) {
        self.failuresBeforeSuccess = failuresBeforeSuccess
        self.credentials = credentials
    }

    func load() throws -> ServerCredentials? {
        lock.lock()
        defer { lock.unlock() }
        loadCount += 1
        if loadCount <= failuresBeforeSuccess {
            throw StubStoreError.unavailable
        }
        return credentials
    }

    func save(_ credentials: ServerCredentials) throws {
        lock.lock()
        defer { lock.unlock() }
        self.credentials = credentials
    }

    func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        credentials = nil
    }
}

enum Fixtures {
    static let mobileSummaryJSON = """
    {
      "server": {
        "daemon_version": "1.2.3-test",
        "auth_required": true,
        "chat_engine_connected": true,
        "chat_engine_name": "test-engine"
      },
      "counts": {
        "desk_waiting": 2,
        "running_runs": 3,
        "terminals_running": 4,
        "terminals_needs_you": 1,
        "terminals_working": 2
      },
      "desk_preview": [
        {
          "id": "decision-1",
          "kind": "approval",
          "card_kind": "review",
          "title": "Approve fixture decision",
          "epic_key": "FIX-1",
          "project_key": "FIX",
          "score": 0.75,
          "oldest_filed_at": "2026-01-02T03:04:05Z"
        },
        {
          "id": "decision-2",
          "kind": "question",
          "card_kind": "info",
          "title": "Second fixture decision",
          "epic_key": null,
          "project_key": null,
          "score": 0.5,
          "oldest_filed_at": null
        }
      ],
      "projects": [
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "key": "FIX",
          "title": "Fixture Project"
        },
        {
          "id": "66666666-7777-8888-9999-000000000000",
          "key": null,
          "title": "Second Fixture Project"
        }
      ],
      "capabilities": {
        "terminal_observe": true,
        "terminal_ready_frame": true,
        "terminal_agent_state": true
      }
    }
    """

    static let terminalRecordJSON = """
    {
      "id": "a1b2c3d4",
      "tmux_session": "conductor-a1b2c3d4",
      "label": "Fixture terminal",
      "preset": "claude",
      "cwd": "/srv/fixture/project",
      "worktree_path": "/srv/fixture/worktrees/a1b2c3d4",
      "repo_id": "11111111-2222-3333-4444-555555555555",
      "created_at": "2026-01-02T03:04:05.123Z",
      "external": false,
      "status": "running",
      "exit_status": null,
      "attached_clients": 2,
      "agent_state": "working",
      "pane_command": "claude",
      "last_activity_at": "2026-01-02T03:05:06+00:00",
      "attention_reason": null
    }
    """

    static let terminalRecordWithNullsJSON = """
    {
      "id": "deadbeef",
      "tmux_session": "conductor-deadbeef",
      "label": null,
      "preset": "shell",
      "cwd": "/srv/fixture/other",
      "worktree_path": null,
      "repo_id": null,
      "created_at": "2026-01-02T03:04:05Z",
      "external": true,
      "status": "exited",
      "exit_status": 0,
      "attached_clients": 0,
      "agent_state": null,
      "pane_command": null,
      "last_activity_at": null,
      "attention_reason": null
    }
    """

    static let externalTerminalJSON = """
    {
      "name": "fixture-external",
      "created_at": "2026-01-02T03:04:05Z",
      "windows": 3,
      "attached_clients": 1,
      "agent_state": "needs_you",
      "pane_command": "bash",
      "last_activity_at": "2026-01-02T03:06:07.5Z",
      "attention_reason": "question"
    }
    """

    static let terminalListJSON = """
    {
      "terminals": [\(terminalRecordJSON)],
      "repo_usage": [],
      "ssh_user": "fixture-user",
      "ssh_host": "fixture-host"
    }
    """

    static let externalListJSON = """
    {"sessions": [\(externalTerminalJSON)]}
    """

    static let deskDecisionsJSON = """
    {
      "filter_live": true,
      "awaiting_brief": 0,
      "decisions": [
        {
          "id": "o1",
          "grouped": false,
          "kind": "approval",
          "card_kind": "work_order",
          "parts": {
            "unblocks": 1,
            "open_tickets": 1,
            "held_runs": 0,
            "waiting_days": 1,
            "kind": "approval"
          },
          "context": "Restart hostd after the deploy: the operator runs it by hand.",
          "brief": {
            "context": {
              "lead": "CoS",
              "bullets": [
                "1 ticket waits on this step"
              ]
            },
            "ask": {
              "question": "Restart hostd after the deploy",
              "bullets": []
            },
            "steps": [
              {
                "text": "Pull the release tag",
                "cmd": "cd /opt/conductor && git fetch origin && git checkout --detach v0.9.0"
              },
              {
                "text": "Restart the daemon and hostd",
                "cmd": "make down; make up DAEMON=container DB=external HOSTD_USER=ccuser"
              },
              {
                "text": "Confirm the handshake is matched",
                "cmd": null
              }
            ],
            "rule": null
          },
          "work_order": {
            "origin": "external",
            "target_hosts": [
              "devmachine"
            ],
            "verify": "the run checks GET /api/v1/state shows the handshake matched."
          },
          "unblocks_note": "Unblocks HARN-201",
          "takeover": false,
          "options": [
            {
              "id": "done",
              "label": "Done — resume & verify",
              "consequences": [
                "The run resumes and verifies"
              ],
              "effect": {
                "type": "done_verify"
              }
            },
            {
              "id": "close",
              "label": "Won't do / Close",
              "consequences": [
                "The ticket closes"
              ],
              "effect": {
                "type": "close_item",
                "outcome": "cancelled",
                "outcome_reason": "declined"
              }
            }
          ],
          "recommendation": null,
          "deploy_wait": null,
          "project": {
            "id": "p-harn",
            "key": "HARN",
            "title": "Harness Improvements"
          },
          "epic": null,
          "lead": {
            "id": "L1",
            "name": "HARN lead"
          },
          "members": [
            {
              "escalation_id": "esc-w1",
              "holder": "owner",
              "filed_at": "2026-10-28T09:00:00Z",
              "question": "Restart hostd after the deploy",
              "item": {
                "id": "t1",
                "key": "HARN-201",
                "title": "Restart hostd after the deploy",
                "goal": "Restart hostd after the deploy",
                "pr": null
              },
              "gate": {
                "kind": "approval"
              }
            }
          ],
          "waiting_tickets": [],
          "detail": null,
          "oldest_filed_at": "2026-10-28T09:00:00Z",
          "chat": {
            "session_id": "S1",
            "last_message_at": "2026-10-28T13:50:00Z",
            "messages": 2,
            "turn_in_progress": true
          }
        }
      ]
    }
    """

    static let conductorSessionJSON = """
    {
      "id": "S1",
      "number": 3,
      "harness": null,
      "model": "claude-sonnet-4.6",
      "effort": "high",
      "status": "open",
      "turns": 2,
      "usage": null,
      "title": null,
      "opened_at": "2026-10-28T13:40:00Z",
      "last_turn_at": "2026-10-28T13:50:00Z",
      "closed_at": null,
      "project_id": "p-harn",
      "decision_id": "o1",
      "decision_key": "HARN-201",
      "decision_state": "open",
      "all_projects": false,
      "epic_id": null,
      "closed_reason": null,
      "brief": null,
      "messages": [
        {
          "role": "user",
          "text": "How long would the restart take on the host?",
          "operatorText": "How long would the restart take on the host?",
          "freshTurn": false,
          "createdAt": "2026-10-28T13:45:00Z",
          "model": "claude-sonnet-4.6",
          "effort": "high"
        },
        {
          "role": "assistant",
          "parts": [
            {
              "type": "text",
              "text": "About two minutes on devmachine. The daemon and hostd both restart, and the handshake check runs once they answer."
            }
          ],
          "createdAt": "2026-10-28T13:45:30Z"
        }
      ],
      "turn_in_progress": true,
      "queued_messages": [],
      "terminal": null
    }
    """
}

func testCredentials(
    origin: String = "https://conductor.example.test",
    token: String = "fixture-token"
) throws -> ServerCredentials {
    ServerCredentials(serverURL: try ServerURL(origin), token: token)
}

func testClient(
    transport: HTTPTransport,
    token: String = "test-token-123"
) throws -> ConductorAPIClient {
    ConductorAPIClient(
        baseURL: try ServerURL("https://conductor.example.test"),
        token: token,
        transport: transport
    )
}
