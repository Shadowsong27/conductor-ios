#if DEBUG
import Foundation
import ConductorCore

/// Answers each API path with fixture data, so the screenshot UI tests run without a server.
/// A path with no fixture answers 404, so a missing fixture shows on screen. Debug builds only.
final class FixtureTransport: HTTPTransport, @unchecked Sendable {
    private let routes: [String: Data]

    init(routes: [String: Data]) {
        self.routes = routes
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let path = request.url?.path ?? ""
        if let body = routes[path] {
            return HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: body)
        }
        return HTTPResponse(statusCode: 404, headers: [:], body: Data("{\"error\":\"no fixture\"}".utf8))
    }
}

/// Fixture session for `-ui-fixtures`. It uses a dummy server and token, and an in-memory credential store,
/// so no screen reaches the network or the Keychain.
enum UIFixtures {
    static let serverText = "https://conductor.example.com"
    static let token = "fixture-token"

    @MainActor
    static func makeSession() -> AppSession {
        guard let serverURL = try? ServerURL(serverText) else {
            return AppSession()
        }
        let store = InMemoryCredentialStore(
            credentials: ServerCredentials(serverURL: serverURL, token: token)
        )
        return AppSession(store: store, transport: FixtureTransport(routes: routes(now: Date())))
    }

    static func routes(now: Date) -> [String: Data] {
        func iso(minutesAgo: Double) -> String {
            ISO8601DateFormatter().string(from: now.addingTimeInterval(-minutesAgo * 60))
        }

        let chat: [String: Any] = [
            "id": "chat-1",
            "label": "Fix the build",
            "harness": "claude",
            "model": "claude-sonnet",
            "effort": "high",
            "mode": "build",
            "cwd": "/srv/conductor",
            "isolated": false,
            "build_allowed": true,
            "status": "idle",
            "last_preview": "Tests pass on the branch.",
            "turns": 3,
            "created_at": iso(minutesAgo: 90),
            "updated_at": iso(minutesAgo: 5),
            "last_turn_at": iso(minutesAgo: 5),
        ]
        let chatTwo: [String: Any] = [
            "id": "chat-2",
            "label": "Review the release notes",
            "harness": "codex",
            "model": "gpt-fixture",
            "effort": "medium",
            "mode": "plan",
            "cwd": "/srv/conductor",
            "isolated": false,
            "build_allowed": false,
            "status": "running",
            "last_preview": "Drafting the summary.",
            "turns": 1,
            "created_at": iso(minutesAgo: 30),
            "updated_at": iso(minutesAgo: 1),
        ]
        let thread: [String: Any] = chat.merging([
            "messages": [
                [
                    "role": "user",
                    "text": "Why does the build fail on main?",
                    "parts": [["type": "text", "text": "Why does the build fail on main?"]],
                    "created_at": iso(minutesAgo: 10),
                ],
                [
                    "role": "assistant",
                    "text": "A test expects an old colour. I changed the test and the build passes.",
                    "parts": [["type": "text", "text": "A test expects an old colour. I changed the test and the build passes."]],
                    "created_at": iso(minutesAgo: 9),
                ],
            ],
            "error": NSNull(),
        ]) { _, new in new }

        let terminal: [String: Any] = [
            "id": "term-1",
            "tmux_session": "conductor-term-1",
            "label": "Build shell",
            "preset": "shell",
            "cwd": "/srv/conductor",
            "worktree_path": NSNull(),
            "repo_id": NSNull(),
            "created_at": iso(minutesAgo: 120),
            "external": false,
            "status": "running",
            "exit_status": NSNull(),
            "attached_clients": 0,
            "agent_state": "needs_you",
            "pane_command": NSNull(),
            "attention_reason": "permission",
            "last_activity_at": iso(minutesAgo: 2),
        ]
        let terminalTwo: [String: Any] = [
            "id": "term-2",
            "tmux_session": "conductor-term-2",
            "label": "Codex review",
            "preset": "codex",
            "cwd": "/srv/conductor",
            "worktree_path": NSNull(),
            "repo_id": NSNull(),
            "created_at": iso(minutesAgo: 45),
            "external": false,
            "status": "running",
            "exit_status": NSNull(),
            "attached_clients": 0,
            "agent_state": "working",
            "pane_command": NSNull(),
            "last_activity_at": iso(minutesAgo: 1),
        ]

        let decision: [String: Any] = [
            "id": "decision-1",
            "kind": "decision",
            "card_kind": "decision",
            "context": "The release branch is ready.",
            "options": [],
            "members": [],
            "oldest_filed_at": iso(minutesAgo: 40),
        ]
        let decisionTwo: [String: Any] = [
            "id": "decision-2",
            "kind": "approval",
            "card_kind": "approval",
            "context": "A new tracker item needs a yes or no.",
            "options": [],
            "members": [],
            "oldest_filed_at": iso(minutesAgo: 75),
        ]

        let run: [String: Any] = [
            "issue_identifier": "CND-101",
            "title": "Add the settings tab",
            "workflow": "code-change",
            "agent": "coder",
            "running": true,
            "status": "running",
            "phase": "build",
            "started_at": iso(minutesAgo: 25),
            "tokens": 12000,
            "host": "dev-devmachine",
            "escalated": false,
            "activity": "working",
            "pr_wait": false,
        ]
        let runTwo: [String: Any] = [
            "issue_identifier": "CND-102",
            "title": "Review the theme colours",
            "workflow": "code-change",
            "agent": "coder",
            "running": false,
            "status": "done",
            "phase": "done",
            "started_at": iso(minutesAgo: 300),
            "finished_at": iso(minutesAgo: 200),
            "escalated": false,
            "activity": "done",
            "pr_wait": false,
        ]

        let summary: [String: Any] = [
            "server": [
                "daemon_version": "0.9.0",
                "auth_required": true,
                "chat_engine_connected": true,
                "chat_engine_name": "Claude",
            ],
            "counts": [
                "desk_waiting": 2,
                "running_runs": 1,
                "terminals_running": 2,
                "terminals_needs_you": 1,
                "terminals_working": 1,
            ],
            "desk_preview": [],
            "projects": [["id": "project-1", "key": "CND", "title": "Conductor"]],
            "capabilities": [
                "terminal_observe": true,
                "terminal_ready_frame": true,
                "terminal_agent_state": true,
                "coding_chats": true,
            ],
        ]

        func json(_ object: Any) -> Data {
            (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        }

        return [
            "/api/v1/mobile/summary": json(summary),
            "/api/v1/state": json(["paused": false, "service_health": []]),
            "/api/v1/coding-chats": json(["chats": [chat, chatTwo]]),
            "/api/v1/coding-chats/chat-1": json(thread),
            "/api/v1/terminals": json(["terminals": [terminal, terminalTwo]]),
            "/api/v1/terminals/external": json(["sessions": []]),
            "/api/v1/conductor/desk/decisions": json([
                "filter_live": true,
                "awaiting_brief": 0,
                "decisions": [decision, decisionTwo],
            ]),
            "/api/v1/conductor/chats": json([
                "chats": [[
                    "session_id": "session-1",
                    "kind": "project",
                    "label": "Conductor review",
                    "url": "/conductor/session-1",
                    "open": true,
                ]],
            ]),
            "/api/v1/runs": json([
                "window": "24h",
                "runs": [run, runTwo],
            ]),
            "/api/tracker/v1/projects": json([
                ["id": "project-1", "level": "project", "key": "CND", "title": "Conductor", "status": "in_progress"],
            ]),
        ]
    }
}

#endif
