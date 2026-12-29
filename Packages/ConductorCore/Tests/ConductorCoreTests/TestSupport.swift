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
                "cmd": "make down; make up DAEMON=container DB=external HOSTD_USER=conductor"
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
              "build-host-2"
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
              "text": "About two minutes on build-host-2. The daemon and hostd both restart, and the handshake check runs once they answer."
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

    static let runsDocumentJSON = """
    {
      "window": "24h",
      "generated_at": "2026-01-02T03:10:00Z",
      "workflows": ["build"],
      "runs": [
        {
          "issue_identifier": "HARN-1",
          "title": "Build the fixture",
          "workflow": "build",
          "agent": "claude",
          "running": true,
          "status": "running",
          "phase": "implement",
          "started_at": "2026-01-02T03:04:05.123456Z",
          "finished_at": null,
          "duration_seconds": null,
          "heartbeat_seconds": 12.5,
          "tokens": 1234,
          "host": "build-host-1",
          "pr_url": "https://github.com/org/repo/pull/7",
          "escalated": false,
          "activity": "working",
          "needs_input": {"count": 2, "reason": "permission_prompt"},
          "pr_wait": false,
          "steps": [{"name": "ignored"}],
          "long_warnings": ["ignored"]
        },
        {
          "issue_identifier": "HARN-2",
          "title": "Finished fixture",
          "workflow": "build",
          "agent": "codex",
          "running": false,
          "status": "done",
          "phase": "done",
          "started_at": "2026-01-02T01:00:00Z",
          "finished_at": "2026-01-02T01:30:00Z",
          "duration_seconds": 1800,
          "heartbeat_seconds": null,
          "tokens": 99,
          "host": "build-host-2",
          "pr_url": null,
          "escalated": true,
          "activity": null,
          "needs_input": null,
          "pr_wait": true
        }
      ]
    }
    """

    static let daemonStateJSON = """
    {
      "paused": true,
      "paused_reason": "maintenance window",
      "paused_at": "2026-01-02T03:00:00Z",
      "hosts": [{"id": "host-1"}],
      "escalations": [{"id": "esc-1"}],
      "service_health": [
        {
          "id": "daemon",
          "label": "Conductor daemon",
          "required": true,
          "configured": true,
          "status": "ok",
          "reason": null,
          "impact": null,
          "since": "2026-01-02T02:00:00Z"
        },
        {
          "id": "tracker",
          "label": "Tracker",
          "required": true,
          "configured": true,
          "status": "degraded",
          "reason": "slow queries",
          "impact": "slower lists",
          "since": null
        },
        {
          "id": "webhook",
          "label": "Push webhook",
          "required": false,
          "configured": true,
          "status": "offline",
          "reason": "connection refused",
          "impact": null,
          "since": null
        },
        {
          "id": "chat",
          "label": "Chat engine",
          "required": false,
          "configured": false,
          "status": "unconfigured",
          "reason": "not set",
          "impact": null,
          "since": null
        },
        {
          "id": "future",
          "label": null,
          "required": false,
          "configured": true,
          "status": "rebooting",
          "reason": null,
          "impact": null,
          "since": null
        }
      ]
    }
    """

    static let trackerItemsJSON = """
    {
      "items": [
        {
          "id": "item-1",
          "level": "epic",
          "key": "FIX-1",
          "title": "Running epic",
          "rank": 1,
          "status": "running",
          "updated_at": "2026-01-02T03:04:05Z"
        },
        {
          "id": "item-2",
          "level": "epic",
          "key": "FIX-2",
          "title": "Done epic",
          "rank": 2,
          "status": "done",
          "updated_at": "2026-01-02T03:04:05Z"
        },
        {
          "id": "item-3",
          "level": "epic",
          "key": "FIX-3",
          "title": "Waiting epic",
          "rank": 3,
          "status": "waiting_on_you",
          "updated_at": null
        },
        {
          "id": "item-4",
          "level": "epic",
          "key": "FIX-4",
          "title": "Brand new epic",
          "rank": 4,
          "status": "brand_new",
          "updated_at": null
        }
      ],
      "total": 4
    }
    """

    static let trackerProjectsJSON = """
    [
      {
        "id": "proj-1",
        "level": "project",
        "key": "FIX",
        "title": "Fixture Project",
        "rank": 1,
        "status": "running",
        "updated_at": "2026-01-02T03:04:05Z"
      },
      {
        "id": "proj-2",
        "level": "project",
        "key": null,
        "title": "Second Fixture Project",
        "status": "brand_new"
      }
    ]
    """

    static let trackerReposJSON = """
    [
      {
        "id": "repo-z",
        "org": "Shadowsong27",
        "name": "zebra",
        "default_branch": "main"
      },
      {
        "id": 42,
        "org": "Shadowsong27",
        "name": "malformed"
      },
      {
        "id": "repo-a",
        "org": "Shadowsong27",
        "name": "alpha"
      }
    ]
    """

    static let stopRunResultJSON = """
    {"stopped": true, "issue_identifier": "HARN-1", "attempt_id": "attempt-1", "escalated": false}
    """

    static let runHandOverResultJSON = """
    {"handed_over": true, "issue_identifier": "HARN-1"}
    """

    static let codingChatOptionsJSON = """
    {
      "harnesses": [
        {
          "harness": "claude",
          "chat_ready": true,
          "models": [
            {"model": "m-claude", "efforts": ["low", "medium", "high"]},
            {"model": "m-claude-high", "efforts": ["high"]}
          ]
        },
        {
          "harness": "agy",
          "chat_ready": true,
          "models": [
            {"model": "m-agy", "efforts": ["low", "medium"]}
          ]
        },
        {
          "harness": "codex",
          "chat_ready": false,
          "models": []
        }
      ],
      "models": ["m-claude", "m-claude-high"],
      "efforts": ["low", "medium", "high"]
    }
    """

    static let codingChatSummaryJSON = """
    {
      "id": "11111111-1111-1111-1111-111111111111",
      "label": "proj",
      "harness": "claude",
      "model": "m-claude",
      "effort": "medium",
      "mode": "build",
      "repo_id": null,
      "cwd": "/work/proj",
      "worktree_path": "/home/u/.worktrees/proj-chat",
      "branch": "coding/chat",
      "isolated": true,
      "build_allowed": true,
      "session_id": "sess-1",
      "status": "idle",
      "last_preview": "Done.",
      "turns": 2,
      "usage": null,
      "created_at": "2026-12-26T03:00:00+00:00",
      "updated_at": "2026-12-26T03:05:00+00:00",
      "last_turn_at": "2026-12-26T03:05:00+00:00",
      "closed_at": null,
      "active_turn": null
    }
    """

    static let codingChatListJSON = """
    {"chats": [\(codingChatSummaryJSON)]}
    """

    static let codingChatViewJSON = """
    {
      "id": "11111111-1111-1111-1111-111111111111",
      "label": "proj",
      "harness": "claude",
      "model": "m-claude",
      "effort": "medium",
      "mode": "build",
      "repo_id": null,
      "cwd": "/work/proj",
      "worktree_path": "/home/u/.worktrees/proj-chat",
      "branch": "coding/chat",
      "isolated": true,
      "build_allowed": true,
      "session_id": "sess-1",
      "status": "idle",
      "last_preview": "Done.",
      "turns": 2,
      "usage": {
        "input_tokens": 2200,
        "output_tokens": 500,
        "cache_read_tokens": 9000,
        "cache_write_tokens": 340,
        "cost_usd": 0.34,
        "context_tokens": 84000,
        "context_window": 200000
      },
      "queued_messages": [
        {
          "id": "q1",
          "text": "Also capture the Settings theme picker in both Light and Dark.",
          "created_at": "2026-12-26T03:04:30+00:00",
          "updated_at": "2026-12-26T03:04:30+00:00"
        }
      ],
      "created_at": "2026-12-26T03:00:00+00:00",
      "updated_at": "2026-12-26T03:05:00+00:00",
      "last_turn_at": "2026-12-26T03:05:00+00:00",
      "closed_at": null,
      "active_turn": {
        "turn_id": "turn-1",
        "state": "running",
        "started_at": "2026-12-26T03:04:00+00:00",
        "stream": "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
      },
      "messages": [
        {
          "role": "user",
          "imported": true,
          "text": "hello",
          "operatorText": "hello from operator",
          "freshTurn": true,
          "createdAt": "2026-12-26T03:01:00+00:00",
          "mode": "build"
        },
        {
          "role": "assistant",
          "imported": true,
          "parts": [
            {"type": "text", "text": "working"},
            {
              "type": "tool",
              "id": "tool-1",
              "name": "Read",
              "path": "src/app.swift",
              "isError": false,
              "card": {"title": "Read app.swift"},
              "input": {"file_path": "src/app.swift"},
              "resultChars": 12
            },
            {"type": "compact", "trigger": "auto", "createdAt": "2026-12-26T03:02:00+00:00"}
          ],
          "createdAt": "2026-12-26T03:03:00+00:00"
        },
        {
          "role": "user",
          "text": "follow-up from operator",
          "operatorText": "follow-up from operator",
          "createdAt": "2026-12-26T03:04:00+00:00"
        }
      ],
      "error": {"code": "run_error", "message": "The agent failed."},
      "options": \(codingChatOptionsJSON)
    }
    """

    static let codingTurnStartedJSON = """
    {
      "turn_id": "turn-1",
      "chat_id": "11111111-1111-1111-1111-111111111111",
      "state": "running",
      "stream": "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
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
