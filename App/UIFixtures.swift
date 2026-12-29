#if DEBUG
import Foundation
import ConductorCore

/// Answers each API path with fixture data, so the screenshot UI tests run without a server.
/// A path with no fixture answers 404, so a missing fixture shows on screen. Debug builds only.
final class FixtureTransport: HTTPTransport, @unchecked Sendable {
    private let routes: [String: Data]
    private let streams: [String: [String]]

    init(routes: [String: Data], streams: [String: [String]] = [:]) {
        self.routes = routes
        self.streams = streams
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let path = request.url?.path ?? ""
        if let body = routes[path] {
            return HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: body)
        }
        return HTTPResponse(statusCode: 404, headers: [:], body: Data("{\"error\":\"no fixture\"}".utf8))
    }

    func lines(_ request: URLRequest) async throws -> HTTPLineStream {
        let path = request.url?.path ?? ""
        if let streamLines = streams[path] {
            let stream = AsyncThrowingStream<String, any Error> { continuation in
                for line in streamLines {
                    continuation.yield(line)
                }
            }
            return HTTPLineStream(
                statusCode: 200,
                headers: ["Content-Type": "application/x-ndjson"],
                lines: stream
            )
        }
        let response = try await send(request)
        let text = String(decoding: response.body, as: UTF8.self)
        let stream = AsyncThrowingStream<String, any Error> { continuation in
            for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                let line = String(rawLine)
                if !line.isEmpty {
                    continuation.yield(line)
                }
            }
            continuation.finish()
        }
        return HTTPLineStream(statusCode: response.statusCode, headers: response.headers, lines: stream)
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
        UserDefaults.standard.set(["chat-resumed"], forKey: CodingChatsCore.resumedKey)
        return AppSession(
            store: store,
            transport: FixtureTransport(routes: routes(now: Date()), streams: streams())
        )
    }

    static func streams() -> [String: [String]] {
        [
            "/api/v1/coding-chats/chat-2/turns/turn-1/stream": [
                "{\"type\":\"tool\",\"id\":\"live-read\",\"name\":\"Read\",\"path\":\".github/workflows/ci.yml\"}",
                "{\"type\":\"tool_result\",\"id\":\"live-read\",\"isError\":false}",
                "{\"type\":\"tool\",\"id\":\"live-edit\",\"name\":\"Edit\",\"path\":\"Tests/SnapshotTests.swift\"}",
            ],
        ]
    }

    static func routes(now: Date) -> [String: Data] {
        func iso(minutesAgo: Double) -> String {
            ISO8601DateFormatter().string(from: now.addingTimeInterval(-minutesAgo * 60))
        }

        let codingOptions: [String: Any] = [
            "harnesses": [
                [
                    "harness": "claude",
                    "chat_ready": true,
                    "models": [
                        ["model": "claude-opus", "efforts": ["low", "medium", "high", "max"]],
                        ["model": "claude-sonnet", "efforts": ["low", "medium", "high"]],
                    ],
                ],
            ],
            "models": ["claude-opus", "claude-sonnet"],
            "efforts": ["low", "medium", "high", "max"],
        ]
        let chat: [String: Any] = [
            "id": "chat-1",
            "label": "Fix the build",
            "harness": "claude",
            "model": "claude-sonnet",
            "effort": "high",
            "mode": "build",
            "cwd": "/srv/conductor",
            "branch": "feat/ios-theme-parity",
            "isolated": true,
            "build_allowed": true,
            "session_id": "session-1",
            "status": "idle",
            "last_preview": "Tests pass on the branch.",
            "turns": 12,
            "usage": [
                "input_tokens": 2200,
                "output_tokens": 500,
                "cache_read_tokens": 9000,
                "cache_write_tokens": 340,
                "cost_usd": 0.34,
                "context_tokens": 84000,
                "context_window": 200000,
            ],
            "options": codingOptions,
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
        let chatResumed: [String: Any] = [
            "id": "chat-resumed",
            "label": "Debug Conductor chat session 3",
            "harness": "agy",
            "model": "gemini-4-neon",
            "effort": "high",
            "mode": "build",
            "cwd": "/srv/agentic-conductor",
            "isolated": false,
            "build_allowed": true,
            "session_id": "48ced859-1111-4222-8333-444444444444",
            "status": "idle",
            "last_preview": "Checking ChatSessions queue persistence on reconnect…",
            "turns": 4,
            "created_at": iso(minutesAgo: 300),
            "updated_at": iso(minutesAgo: 8),
            "last_turn_at": iso(minutesAgo: 8),
        ]
        let richText = """
        ### Theme & Markdown Fixes Ready

        A test expects an old colour. I changed the test and the build passes.

        - Defaults follow `System` (`notion-light` + `catppuccin-frappe`)
        - Headings, lists, and tables render cleanly

        | Surface | Notion Light | Frappé |
        | --- | --- | --- |
        | Chrome | #f2f2ef | #232634 |
        | Canvas | #fafaf9 | #292c3c |

        ```swift
        ThemeRegistry.resolve(
          mode: .system,
          light: .notionLight,
          dark: .catppuccinFrappe
        )
        ```
        """
        var assistantParts: [[String: Any]] = [
            [
                "type": "tool",
                "id": "tool-1",
                "name": "Read",
                "path": "App/Theme.swift",
                "isError": false,
                "isFinished": true,
                "input": ["file_path": "App/Theme.swift"],
                "resultChars": 420,
            ],
            [
                "type": "tool",
                "id": "tool-2",
                "name": "Read",
                "path": "App/Chat/MessageText.swift",
                "isError": false,
                "isFinished": true,
                "input": ["file_path": "App/Chat/MessageText.swift"],
                "resultChars": 260,
            ],
            [
                "type": "tool",
                "id": "tool-3",
                "name": "Read",
                "path": "Packages/ConductorCore/Sources/ConductorCore/Chat/MarkdownBlocks.swift",
                "isError": false,
                "isFinished": true,
                "input": ["file_path": "Packages/ConductorCore/Sources/ConductorCore/Chat/MarkdownBlocks.swift"],
                "resultChars": 512,
            ],
            [
                "type": "tool",
                "id": "tool-4",
                "name": "Bash",
                "isError": false,
                "isFinished": true,
                "input": ["command": "swift test --package-path Packages/ConductorCore"],
                "card": ["title": "swift test --package-path Packages/ConductorCore"],
                "resultChars": 128,
            ],
        ]
        assistantParts.append(["type": "text", "text": richText])

        let thread: [String: Any] = chat.merging([
            "messages": [
                [
                    "role": "user",
                    "text": "Why does the build fail on main?",
                    "parts": [["type": "text", "text": "Why does the build fail on main?"]],
                    "createdAt": iso(minutesAgo: 10),
                ],
                [
                    "role": "assistant",
                    "text": richText,
                    "parts": assistantParts,
                    "created_at": iso(minutesAgo: 9),
                ],
            ],
            "error": NSNull(),
        ]) { _, new in new }
        let resumedMessages: [[String: Any]] = [
            [
                "role": "user",
                "imported": true,
                "text": "Check why Coding Chat session 3 dropped events after reconnect.",
                "operatorText": "Check why Coding Chat session 3 dropped events after reconnect.",
                "createdAt": iso(minutesAgo: 40),
            ],
            [
                "role": "assistant",
                "imported": true,
                "text": "Traced the drop to the SSE cursor resetting when the client reconnects after a turn finishes. Fixed in CodingTurnStream.swift.",
                "parts": [[
                    "type": "text",
                    "text": "Traced the drop to the SSE cursor resetting when the client reconnects after a turn finishes. Fixed in CodingTurnStream.swift.",
                ]],
                "createdAt": iso(minutesAgo: 39),
            ],
            [
                "role": "user",
                "text": "Great — now check if queued messages survive a backgrounded app too.",
                "operatorText": "Great — now check if queued messages survive a backgrounded app too.",
                "createdAt": iso(minutesAgo: 7),
            ],
            [
                "role": "assistant",
                "text": "Checking ChatSessions queue persistence on reconnect…",
                "parts": [[
                    "type": "text",
                    "text": "Checking ChatSessions queue persistence on reconnect…",
                ]],
                "createdAt": iso(minutesAgo: 6),
            ],
        ]
        let resumedThread: [String: Any] = chatResumed.merging([
            "messages": resumedMessages,
            "error": NSNull(),
        ]) { _, new in new }

        let activeTurn: [String: Any] = [
            "turn_id": "turn-1",
            "state": "running",
            "started_at": ISO8601DateFormatter().string(from: now.addingTimeInterval(-8)),
            "stream": "/api/v1/coding-chats/chat-2/turns/turn-1/stream",
        ]
        let chatTwoThread: [String: Any] = chatTwo.merging([
            "messages": [
                [
                    "role": "user",
                    "text": "Review the release notes and draft a summary.",
                    "parts": [["type": "text", "text": "Review the release notes and draft a summary."]],
                    "created_at": iso(minutesAgo: 2),
                ],
            ],
            "active_turn": activeTurn,
            "error": NSNull(),
        ]) { _, new in new }

        let queuedMessage: [String: Any] = [
            "id": "queued-1",
            "text": "Also capture the Settings theme picker in both Light and Dark.",
            "created_at": iso(minutesAgo: 0),
            "updated_at": iso(minutesAgo: 0),
        ]
        let queuedTurn: [String: Any] = [
            "chat_id": "chat-2",
            "state": "queued",
            "queued_message": queuedMessage,
            "queued_messages": [queuedMessage],
            "turn_id": "turn-1",
            "stream": "/api/v1/coding-chats/chat-2/turns/turn-1/stream",
        ]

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

        let agenticWorkspace: [String: Any] = [
            "workspace_id": "ws-agentic-conductor",
            "number": 1,
            "label": "agentic-conductor",
            "focused": true,
            "tab_count": 5,
            "pane_count": 5,
            "agent_count": 1,
            "agent_status": "done",
            "agents": [
                [
                    "pane_id": "pane-1",
                    "name": "lead",
                    "agent": "agy",
                    "agent_status": "done",
                ],
            ],
        ]
        let hexlineWorkspace: [String: Any] = [
            "workspace_id": "ws-hexline",
            "number": 2,
            "label": "hexline",
            "focused": false,
            "tab_count": 4,
            "pane_count": 4,
            "agent_count": 4,
            "agent_status": "idle",
            "agents": [
                [
                    "pane_id": "pane-2",
                    "name": "tests",
                    "agent": "codex",
                    "agent_status": "idle",
                ],
            ],
        ]
        let hlStacksWorkspace: [String: Any] = [
            "workspace_id": "ws-hl-stacks",
            "number": 3,
            "label": "hl-stacks",
            "focused": false,
            "tab_count": 5,
            "pane_count": 5,
            "agent_count": 1,
            "agent_status": "idle",
            "agents": [
                [
                    "pane_id": "pane-3",
                    "name": "shell",
                    "agent": "claude",
                    "agent_status": "idle",
                ],
            ],
        ]
        let herdrDefault: [String: Any] = [
            "name": "default",
            "created_at": iso(minutesAgo: 240),
            "windows": 3,
            "attached_clients": 0,
            "agent_state": NSNull(),
            "pane_command": NSNull(),
            "last_activity_at": iso(minutesAgo: 3),
            "attention_reason": NSNull(),
            "source": "herdr",
            "workspaces": [agenticWorkspace, hexlineWorkspace, hlStacksWorkspace],
            "agent_count": 6,
        ]
        let moshWorkspace: [String: Any] = [
            "workspace_id": "ws-mosh-trial",
            "number": 1,
            "label": "mosh-trial",
            "focused": true,
            "tab_count": 2,
            "pane_count": 2,
            "agent_count": 0,
            "agent_status": "idle",
        ]
        let herdrMosh: [String: Any] = [
            "name": "mosh-trial",
            "created_at": iso(minutesAgo: 90),
            "windows": 1,
            "attached_clients": 0,
            "agent_state": NSNull(),
            "pane_command": NSNull(),
            "last_activity_at": iso(minutesAgo: 20),
            "attention_reason": NSNull(),
            "source": "herdr",
            "workspaces": [moshWorkspace],
            "agent_count": 0,
        ]
        let tmuxOne: [String: Any] = [
            "name": "hexline-delivery",
            "created_at": iso(minutesAgo: 180),
            "windows": 1,
            "attached_clients": 0,
            "agent_state": "idle",
            "pane_command": "python3",
            "last_activity_at": iso(minutesAgo: 15),
            "source": "tmux",
        ]
        let tmuxTwo: [String: Any] = [
            "name": "ideas-sweep-review-8799",
            "created_at": iso(minutesAgo: 200),
            "windows": 1,
            "attached_clients": 0,
            "agent_state": "idle",
            "pane_command": "python3",
            "last_activity_at": iso(minutesAgo: 25),
            "source": "tmux",
        ]

        let externalOne: [String: Any] = [
            "session_id": "48ced859-1111-4222-8333-444444444444",
            "harness": "agy",
            "title": "Debug Conductor chat session 3",
            "cwd": "/srv/agentic-conductor",
            "updated_at": iso(minutesAgo: 30),
            "in_herdr": true,
            "coding_chat_id": NSNull(),
        ]
        let externalTwo: [String: Any] = [
            "session_id": "01a29c3e-2222-4333-8444-555555555555",
            "harness": "codex",
            "title": "Refresh shared HUD chrome",
            "cwd": "/srv/hexline",
            "updated_at": iso(minutesAgo: 120),
            "in_herdr": true,
            "coding_chat_id": NSNull(),
        ]
        let externalThree: [String: Any] = [
            "session_id": "5e01f04c-3333-4444-8555-666666666666",
            "harness": "claude",
            "title": "hl-stacks-rc",
            "cwd": "/srv/hl-stacks",
            "updated_at": iso(minutesAgo: 180),
            "in_herdr": false,
            "coding_chat_id": NSNull(),
        ]
        let externalFour: [String: Any] = [
            "session_id": "c78451ba-4444-4555-8666-777777777777",
            "harness": "agy",
            "title": "Autopilot HARN-4548",
            "cwd": "/srv/agentic-conductor",
            "updated_at": iso(minutesAgo: 240),
            "in_herdr": false,
            "coding_chat_id": NSNull(),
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
            "host": "build-host",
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
            "/api/v1/coding-chats": json(["chats": [chat, chatResumed, chatTwo]]),
            "/api/v1/coding-chats/options": json(codingOptions),
            "/api/v1/coding-chats/chat-1": json(thread),
            "/api/v1/coding-chats/chat-resumed": json(resumedThread),
            "/api/v1/coding-chats/external": json([
                "sessions": [externalOne, externalTwo, externalThree, externalFour],
            ]),
            "/api/v1/coding-chats/chat-2": json(chatTwoThread),
            "/api/v1/coding-chats/chat-2/turns": json(queuedTurn),
            "/api/v1/terminals": json(["terminals": [terminal, terminalTwo]]),
            "/api/v1/terminals/external": json([
                "sessions": [herdrDefault, herdrMosh, tmuxOne, tmuxTwo],
            ]),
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
