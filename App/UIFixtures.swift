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
        // A route keyed by `path?level=…` wins over the path alone (the task read and the epic read
        // share one items path).
        if let level = Self.levelQuery(request), let body = routes["\(path)?level=\(level)"] {
            return HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: body)
        }
        if let body = routes[path] {
            return HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: body)
        }
        return HTTPResponse(statusCode: 404, headers: [:], body: Data("{\"error\":\"no fixture\"}".utf8))
    }

    private static func levelQuery(_ request: URLRequest) -> String? {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        return components.queryItems?.first { $0.name == "level" }?.value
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
            "/api/v1/conductor/epics/epic-2/autopilot-chat/stream": [
                #"{"type":"tool","id":"epic-read-1","name":"read_file","path":"docs/design/ios-chat-polish-preview.html","inputText":"{\"Path\":\"docs/design/ios-chat-polish-preview.html\",\"StartLine\":1,\"EndLine\":120}"}"#,
                #"{"type":"tool_result","id":"epic-read-1","isError":false,"resultChars":3940,"resultText":"<!doctype html>\n... cut preview …"}"#,
                #"{"type":"tool","id":"epic-search","name":"batch_search","inputText":"{\"query\":\"chips\",\"path\":\"App/Epic\"}"}"#,
                #"{"type":"tool_result","id":"epic-search","isError":false,"resultChars":612}"#,
                #"{"type":"tool","id":"epic-run","name":"run_command","inputText":"swift test --filter EpicChat"}"#,
            ],
            "/api/v1/coding-chats/chat-2/turns/turn-1/stream": [
                #"{"type":"tool","id":"live-read-1","name":"read_file","path":"App/Chat/ChatPicker.swift","inputText":"{\"Path\":\"/srv/conductor/App/Chat/ChatPicker.swift\",\"StartLine\":1,\"EndLine\":172}"}"#,
                #"{"type":"tool_result","id":"live-read-1","isError":false,"resultChars":4812,"resultText":"import SwiftUI\nimport ConductorCore\n\n@MainActor\nstruct ChatPickerSheet: View {}"}"#,
                #"{"type":"tool","id":"live-read-2","name":"read_file","path":"App/Coding/MarkdownBlockView.swift","inputText":"{\"Path\":\"/srv/conductor/App/Coding/MarkdownBlockView.swift\"}"}"#,
                #"{"type":"tool_result","id":"live-read-2","isError":false,"resultChars":6104}"#,
                #"{"type":"tool","id":"live-search","name":"mcp__conductor__batch_search","inputText":"{\"query\":\"inputText|resultText\",\"path\":\"src\"}"}"#,
                #"{"type":"tool_result","id":"live-search","isError":false,"resultChars":1420}"#,
                #"{"type":"tool","id":"live-edit","name":"edit_file","path":"App/Coding/ToolCallCard.swift","inputText":"{\"Path\":\"/srv/conductor/App/Coding/ToolCallCard.swift\"}"}"#,
                #"{"type":"tool_result","id":"live-edit","isError":false,"resultChars":86}"#,
                #"{"type":"tool","id":"live-run","name":"run_command","inputText":"swift test --filter CodingToolGroups"}"#,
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
                [
                    "harness": "agy",
                    "chat_ready": true,
                    "models": [
                        ["model": "gemini-4-neon", "efforts": ["low", "medium", "high"]],
                    ],
                ],
            ],
            "models": ["claude-opus", "claude-sonnet", "gemini-4-neon"],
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
            "harness": "agy",
            "model": "gemini-4-neon",
            "effort": "medium",
            "mode": "plan",
            "cwd": "/srv/conductor",
            "isolated": false,
            "build_allowed": false,
            "status": "running",
            "last_preview": "Drafting the summary.",
            "turns": 1,
            "options": codingOptions,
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

        let epicOneRef: [String: Any] = [
            "id": "epic-1",
            "key": "CND-4897",
            "title": "Conductor iOS UX Overhaul",
        ]
        let decision: [String: Any] = [
            "id": "decision-1",
            "kind": "decision",
            "card_kind": "decision",
            "context": "The release branch is ready.",
            "brief": [
                "context": [
                    "lead": "Quota is back, so the release can start.",
                    "bullets": [
                        "All wave checks are green.",
                        "The release needs one yes before it ships.",
                    ],
                ],
                "ask": [
                    "question": "The release branch is ready.",
                    "bullets": [],
                ],
                "steps": [],
            ],
            "recommendation": [
                "option_id": "opt-ship",
                "why": "Every check is green and the rollback is one command.",
            ],
            "options": [
                ["id": "opt-ship", "label": "Ship it now", "consequences": ["Merges to main today."]],
                ["id": "opt-hold", "label": "Hold one day", "consequences": ["Waits for the weekly review."]],
                ["id": "opt-skip", "label": "Skip this release", "consequences": []],
            ],
            "members": [
                ["question": "Ship the release?", "item": ["key": "CND-4911", "title": "Quota exhausted"]],
            ],
            "epic": epicOneRef,
            "oldest_filed_at": iso(minutesAgo: 40),
        ]
        let decisionTwo: [String: Any] = [
            "id": "decision-2",
            "kind": "approval",
            "card_kind": "approval",
            "context": "A new tracker item needs a yes or no.",
            "options": [],
            "members": [],
            "epic": epicOneRef,
            "oldest_filed_at": iso(minutesAgo: 75),
        ]
        let foregroundItem: [String: Any] = [
            "id": "fg-1",
            "kind": "work_order",
            "card_kind": "foreground",
            "context": "Add the sign-in screen copy.",
            "options": [],
            "members": [
                ["question": "Add the sign-in copy", "item": ["key": "CND-4920", "title": "Sign-in copy"]],
            ],
            "project": ["key": "CND"],
            "epic": epicOneRef,
            "oldest_filed_at": iso(minutesAgo: 15),
        ]

        let trackerItemCND4911: [String: Any] = [
            "id": "item-4911",
            "level": "feature",
            "key": "CND-4911",
            "title": "Quota exhausted",
            "status": "waiting_on_you",
            "goal": "Restore the quota before the next wave starts.",
            "parent_id": "epic-1",
            "links": [
                ["from_item_id": "item-4910", "to_item_id": "item-4911", "kind": "blocks"],
            ],
        ]
        let trackerEpicOne: [String: Any] = [
            "id": "epic-1",
            "level": "epic",
            "key": "CND-4897",
            "title": "Conductor iOS UX Overhaul",
            "status": "running",
            "epic_mode": "autopilot",
            "goal": "Ship the iOS UX overhaul in four waves.",
            "links": [],
        ]
        let trackerItem4910: [String: Any] = [
            "id": "item-4910",
            "level": "task",
            "key": "CND-4910",
            "title": "Wave 3 prep",
            "status": "running",
            "parent_id": "epic-1",
            "links": [],
        ]

        let epicUsage: [String: Any] = [
            "input_tokens": 4200,
            "output_tokens": 900,
            "cache_read_tokens": 12000,
            "cache_write_tokens": 800,
            "cost_usd": 0.42,
            "context_tokens": 76000,
            "context_window": 200000,
        ]
        let epicTwoUsage: [String: Any] = [
            "input_tokens": 1800,
            "output_tokens": 200,
            "cache_read_tokens": 5000,
            "cache_write_tokens": 300,
            "cost_usd": 0.12,
            "context_tokens": 62000,
            "context_window": 200000,
        ]
        let epicReplyText = """
        All 4 iOS overhaul waves and your `herdr`/resume PRs are merged on `main`:

        - **PR #14** — Model/Effort sheet, context ring + `/compact`, message queueing.
        - **PR #13** — unified `herdr` + `tmux` discovery and `New | Existing` resume.

        CND-4911 still waits on your call before the next wave.
        """
        let epicOneUserMessage: [String: Any] = [
            "role": "user",
            "text": "Keep going on the remaining iOS PRs and let me know when it's ready to run in Xcode.",
            "createdAt": iso(minutesAgo: 125),
        ]
        let epicOneReplyMessage: [String: Any] = [
            "role": "assistant",
            "text": epicReplyText,
            "parts": [["type": "text", "text": epicReplyText]],
            "createdAt": iso(minutesAgo: 2),
        ]
        let epicOneUsage = epicUsage
        let epicOneSession: [String: Any] = [
            "id": "sess-open-1",
            "status": "open",
            "turns": 14,
            "harness": "claude",
            "model": "sonnet",
            "effort": "high",
            "usage": epicOneUsage,
            "opened_at": iso(minutesAgo: 300),
            "last_turn_at": iso(minutesAgo: 2),
            "title": "Wave 4 iOS push",
            "messages": [epicOneUserMessage, epicOneReplyMessage],
            "queued_messages": [],
        ]
        let epicOneSnapshot: [String: Any] = [
            "epic_id": "epic-1",
            "agent_ready": true,
            "session": epicOneSession,
            "turn_in_progress": false,
        ]
        let epicOneOpenEntry: [String: Any] = [
            "id": "sess-open-1",
            "status": "open",
            "turns": 14,
            "harness": "claude",
            "model": "sonnet",
            "effort": "high",
            "title": "Wave 4 iOS push",
            "opened_at": iso(minutesAgo: 300),
            "last_turn_at": iso(minutesAgo: 2),
        ]
        let epicOneClosedEntry: [String: Any] = [
            "id": "sess-closed-1",
            "status": "closed",
            "turns": 22,
            "harness": "claude",
            "model": "sonnet",
            "effort": "high",
            "title": "Theme parity & policy guards",
            "opened_at": iso(minutesAgo: 2100),
            "closed_at": iso(minutesAgo: 1560),
            "last_turn_at": iso(minutesAgo: 1560),
        ]
        let epicOneAnswerDecision: [String: Any] = [
            "id": "dec-1",
            "question": "[CND-4948] approval: Finish?",
            "decision": "Finish as is",
            "rationale": "PR #2287 passed all unit tests and conductor-review on a CLEAN head; answered prose O1 so the daemon finishes the merge without restarting the build and re-queues nothing. CND-4948 then records the policy note and CND-4950 confirms the follow-up is stable.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 120),
        ]
        let epicOneDecisionTwo: [String: Any] = [
            "id": "dec-2",
            "question": "[CND-4946] approval: Continue build",
            "decision": "Continue build",
            "rationale": "Converging cleanly on 5/5 commits; approved up to 10.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 200),
        ]
        let epicOneDecisionThree: [String: Any] = [
            "id": "dec-3",
            "question": "[CND-4911] approval: Resume after public flip",
            "decision": "Resume after public flip",
            "rationale": "Operator authorized switching conductor-ios to public.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 260),
        ]
        let epicOneDecisionFour: [String: Any] = [
            "id": "dec-4",
            "question": "[CND-4890] choice: Pick a layout",
            "decision": "Stacked",
            "rationale": "Easier to scan on a phone.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 320),
        ]
        let epicOneDecisionFive: [String: Any] = [
            "id": "dec-5",
            "question": "Scope the first wave",
            "decision": "Ship the chat",
            "rationale": "Smallest visible step.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 380),
        ]
        let epicOneAnswerAction: [String: Any] = [
            "id": "action-answer-1",
            "kind": "answer",
            "at": iso(minutesAgo: 12),
            "item_key": "CND-4948",
            "decision": epicOneAnswerDecision,
        ]
        let epicOneHandoffAction: [String: Any] = [
            "id": "action-handoff-1",
            "kind": "handoff",
            "at": iso(minutesAgo: 120),
            "item_key": "CND-4911",
            "item_title": "Quota exhausted",
            "red_line": "money",
            "settled": false,
            "desk_decision_id": "decision-1",
        ]
        let epicOneActions: [String: Any] = [
            "session": ["id": "sess-open-1", "turns": 14],
            "turn_in_progress": false,
            "truncated": false,
            "actions": [epicOneAnswerAction, epicOneHandoffAction],
        ]
        let epicOnePolicy: [String: Any] = [
            "epic_id": "epic-1",
            "epic_mode": "autopilot",
            "revision": 5,
            "auto_drive_policy": [
                "ui_design_board": "required",
                "release_closeout": "manual",
                "north_star_brief": "Deliver visual and UX parity between Conductor iOS and Conductor Web (17 themes, 5-tab nav, Settings), upgrade Coding Chat, and add deterministic UI evidence guards.",
                "guardrails": [
                    "Never waive UI design boards.",
                    "Port exact Web theme tokens.",
                    "Never commit .xcodeproj or signing secrets.",
                    "Keep pull requests small and focused.",
                    "No backend change without a ticket.",
                ],
            ],
        ]
        let epicOneDecisions: [[String: Any]] = [
            epicOneAnswerDecision,
            epicOneDecisionTwo,
            epicOneDecisionThree,
            epicOneDecisionFour,
            epicOneDecisionFive,
        ]
        let epicPastSession: [String: Any] = [
            "id": "sess-closed-1",
            "status": "closed",
            "turns": 22,
            "harness": "claude",
            "model": "sonnet",
            "effort": "high",
            "opened_at": iso(minutesAgo: 2100),
            "closed_at": iso(minutesAgo: 1560),
            "messages": [
                [
                    "role": "user",
                    "text": "Refine the theme tokens for Settings.",
                    "createdAt": iso(minutesAgo: 1800),
                ],
                [
                    "role": "assistant",
                    "text": "Ported the Notion Light and Catppuccin Frappé tokens.",
                    "parts": [[
                        "type": "text",
                        "text": "Ported the Notion Light and Catppuccin Frappé tokens.",
                    ]],
                    "createdAt": iso(minutesAgo: 1780),
                ],
            ],
            "queued_messages": [],
            "turn_in_progress": false,
        ]

        let epicTwoUserMessage: [String: Any] = [
            "role": "user",
            "text": "Review the release notes and draft a summary.",
            "createdAt": iso(minutesAgo: 2),
        ]
        let epicTwoQueuedMessage: [String: Any] = [
            "id": "queued-epic-1",
            "text": "Also capture the Settings theme picker in both Light and Dark.",
            "created_at": iso(minutesAgo: 0),
        ]
        let epicTwoSession: [String: Any] = [
            "id": "sess-open-2",
            "status": "open",
            "turns": 3,
            "harness": "claude",
            "model": "sonnet",
            "effort": "high",
            "usage": epicTwoUsage,
            "opened_at": iso(minutesAgo: 60),
            "last_turn_at": iso(minutesAgo: 1),
            "title": "Wave 5 release notes",
            "messages": [epicTwoUserMessage],
            "queued_messages": [epicTwoQueuedMessage],
        ]
        let epicTwoSnapshot: [String: Any] = [
            "epic_id": "epic-2",
            "agent_ready": true,
            "session": epicTwoSession,
            "turn_in_progress": true,
        ]
        let epicTwoSessions: [[String: Any]] = [
            [
                "id": "sess-open-2",
                "status": "open",
                "turns": 3,
                "harness": "claude",
                "model": "sonnet",
                "effort": "high",
                "title": "Wave 5 release notes",
                "opened_at": iso(minutesAgo: 60),
                "last_turn_at": iso(minutesAgo: 1),
            ],
        ]
        let epicTwoActions: [String: Any] = [
            "session": ["id": "sess-open-2", "turns": 3],
            "turn_in_progress": true,
            "truncated": false,
            "actions": [],
        ]
        let epicTwoPolicy: [String: Any] = [
            "epic_id": "epic-2",
            "epic_mode": "standard",
            "revision": 2,
            "auto_drive_policy": [
                "ui_design_board": "required",
                "release_closeout": "manual",
                "north_star_brief": "Harden the core seams and keep the chat screens within the existing view budgets.",
                "guardrails": [
                    "Never waive UI design boards.",
                    "Keep pull requests small and focused.",
                ],
            ],
        ]
        let epicTwoDecisionOne: [String: Any] = [
            "id": "dec-2-1",
            "question": "[CND-4970] approval: Continue wave",
            "decision": "Continue wave",
            "rationale": "The remaining seams are covered by tests.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 90),
        ]
        let epicTwoDecisionTwo: [String: Any] = [
            "id": "dec-2-2",
            "question": "[CND-4969] choice: Keep polling interval",
            "decision": "Ten seconds",
            "rationale": "Matches the action poll interval.",
            "status": "active",
            "promoted_rule_id": NSNull(),
            "override_decision": NSNull(),
            "created_at": iso(minutesAgo: 140),
        ]
        let epicTwoDecisions: [[String: Any]] = [epicTwoDecisionOne, epicTwoDecisionTwo]

        let autopilotOptions: [String: Any] = [
            "harnesses": [
                [
                    "harness": "claude",
                    "chat_ready": true,
                    "models": [
                        ["model": "sonnet", "efforts": ["low", "medium", "high", "max"]],
                        ["model": "opus", "efforts": ["high"]],
                    ],
                ],
                [
                    "harness": "codex",
                    "chat_ready": true,
                    "models": [
                        ["model": "gpt-fixture", "efforts": ["low", "medium", "high"]],
                    ],
                ],
                [
                    "harness": "agy",
                    "chat_ready": false,
                    "models": [],
                ],
            ],
            "default_harness": "claude",
            "default_model": "sonnet",
            "default_effort": "high",
        ]

        func feature(
            _ id: String,
            key: String,
            title: String,
            status: String = "running",
            outcome: String? = nil,
            blockers: [[String: Any]] = []
        ) -> [String: Any] {
            var item: [String: Any] = [
                "id": id,
                "key": key,
                "title": title,
                "status": status,
                "blockers": blockers,
            ]
            item["outcome"] = outcome ?? NSNull()
            return item
        }
        // CND-4911 waits on the user, with a direct blocker CND-4910 and one chain blocker that the
        // card does not show (the chain row carries via_blocker_id).
        let waitingFeature = feature(
            "item-4911",
            key: "CND-4911",
            title: "Quota exhausted",
            status: "waiting_on_you",
            blockers: [
                ["id": "item-4910", "key": "CND-4910", "title": "Wave 3 prep", "status": "running"],
                ["id": "item-4905", "key": "CND-4905", "title": "Quota probe", "status": "running", "via_blocker_id": "item-4910"],
            ]
        )
        let runningFeatures: [[String: Any]] = [
            feature("feature-4912", key: "CND-4912", title: "Roadmap cards"),
            feature("feature-4913", key: "CND-4913", title: "Settings polish"),
        ]
        let doneFeatures: [[String: Any]] = (0..<8).map { index in
            feature("epic-1-done-\(index)", key: "CND-480\(index)", title: "Shipped wave \(index)", outcome: "done")
        }
        let epicOneFeatures: [[String: Any]] = [waitingFeature] + runningFeatures + doneFeatures
        let epicTwoFeatures: [[String: Any]] =
            (0..<4).map { feature("epic-2-run-\($0)", key: "CND-498\($0)", title: "Core seam \($0)") }
        let epicThreeFeatures: [[String: Any]] = [
            feature("epic-3-plan-0", key: "CND-4301", title: "Archive old decisions", status: "planned"),
        ]
        let unplacedFeatures: [[String: Any]] = [
            feature("item-5241", key: "CND-5241", title: "Sign-in copy intake", status: "planned"),
        ]
        let epicOneRoadmap: [String: Any] = [
            "id": "epic-1",
            "key": "CND-4897",
            "title": "Conductor iOS UX Overhaul",
            "status": "in_progress",
            "epic_mode": "autopilot",
            "has_north_star_brief": true,
            "decision_count": 5,
            "features": epicOneFeatures,
        ]
        let epicTwoRoadmap: [String: Any] = [
            "id": "epic-2",
            "key": "CND-4970",
            "title": "Core Seam Hardening & RSI v2",
            "status": "in_progress",
            "epic_mode": "standard",
            "has_north_star_brief": true,
            "decision_count": 2,
            "features": epicTwoFeatures,
        ]
        let epicThreeRoadmap: [String: Any] = [
            "id": "epic-3",
            "key": "CND-4300",
            "title": "Desk cleanup",
            "status": "paused",
            "epic_mode": "paused",
            "has_north_star_brief": false,
            "decision_count": 0,
            "features": epicThreeFeatures,
        ]
        // Three tasks under CND-4912: one done, one running, one planned.
        func task(_ id: String, key: String, title: String, status: String, outcome: String? = nil, rank: Int) -> [String: Any] {
            var item: [String: Any] = [
                "id": id,
                "key": key,
                "title": title,
                "status": status,
                "parent_id": "feature-4912",
                "rank": rank,
            ]
            item["outcome"] = outcome ?? NSNull()
            return item
        }
        let roadmapTasks: [[String: Any]] = [
            task("task-4921", key: "CND-4921", title: "Card header layout", status: "done", outcome: "done", rank: 1),
            task("task-4922", key: "CND-4922", title: "Feature status pills", status: "running", rank: 2),
            task("task-4923", key: "CND-4923", title: "Done footer toggle", status: "planned", rank: 3),
        ]
        let taskCND4921: [String: Any] = [
            "id": "task-4921",
            "level": "task",
            "key": "CND-4921",
            "title": "Card header layout",
            "status": "done",
            "outcome": "done",
            "parent_id": "feature-4912",
            "links": [],
        ]
        let epicOneItem: [String: Any] = [
            "id": "epic-1",
            "level": "epic",
            "key": "CND-4897",
            "title": "Conductor iOS UX Overhaul",
            "rank": 1,
            "status": "in_progress",
            "tracker": "native",
            "epic_mode": "autopilot",
        ]
        let epicThreeItem: [String: Any] = [
            "id": "epic-3",
            "level": "epic",
            "key": "CND-4300",
            "title": "Desk cleanup",
            "rank": 3,
            "status": "paused",
            "tracker": "native",
            "epic_mode": "paused",
        ]
        let epicTwoItem: [String: Any] = [
            "id": "epic-2",
            "level": "epic",
            "key": "CND-4970",
            "title": "Core Seam Hardening & RSI v2",
            "rank": 2,
            "status": "in_progress",
            "tracker": "native",
            "epic_mode": "standard",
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
            "/api/v1/state": json([
                "paused": false,
                "service_health": [],
                "autopilot": [
                    "gate_mode": "act",
                    "epics": [
                        [
                            "id": "epic-1",
                            "key": "CND-4897",
                            "project_key": "CND",
                            "title": "Conductor iOS UX Overhaul",
                            "running": 2,
                            "decisions": 5,
                        ],
                        [
                            "id": "epic-2",
                            "key": "CND-4970",
                            "project_key": "CND",
                            "title": "Core Seam Hardening & RSI v2",
                            "running": 4,
                            "decisions": 2,
                        ],
                    ],
                ],
            ]),
            "/api/v1/coding-chats": json(["chats": [chat, chatResumed, chatTwo]]),
            "/api/v1/coding-chats/options": json(codingOptions),
            "/api/v1/coding-chats/chat-1": json(thread),
            "/api/v1/coding-chats/chat-resumed": json(resumedThread),
            "/api/v1/coding-chats/external": json([
                "sessions": [externalOne, externalTwo, externalThree, externalFour],
            ]),
            "/api/v1/coding-chats/chat-2": json(chatTwoThread),
            "/api/v1/coding-chats/chat-2/turns": json(queuedTurn),
            "/api/v1/coding-chats/chat-2/queue/queued-1": json(["ok": true]),
            "/api/v1/terminals": json(["terminals": [terminal, terminalTwo]]),
            "/api/v1/terminals/external": json([
                "sessions": [herdrDefault, herdrMosh, tmuxOne, tmuxTwo],
            ]),
            "/api/v1/conductor/desk/decisions": json([
                "filter_live": true,
                "awaiting_brief": 0,
                "decisions": [decision, decisionTwo],
            ]),
            "/api/v1/conductor/desk/foreground": json([
                "foreground": [foregroundItem],
            ]),
            "/api/tracker/v1/items/by-key/CND-4897": json(trackerEpicOne),
            "/api/tracker/v1/items/by-key/CND-4911": json(trackerItemCND4911),
            "/api/tracker/v1/items/by-key/CND-4921": json(taskCND4921),
            "/api/tracker/v1/items/epic-1": json(trackerEpicOne),
            "/api/tracker/v1/items/item-4910": json(trackerItem4910),
            "/api/v1/conductor/chats": json([
                "chats": [
                    [
                        "session_id": "chat-main",
                        "kind": "main",
                        "label": "main Conductor chat",
                        "url": "/conductor/chat-main",
                        "open": true,
                    ],
                    [
                        "session_id": "session-1",
                        "kind": "project",
                        "label": "CND Conductor chat",
                        "url": "/conductor/session-1",
                        "open": true,
                    ],
                    [
                        "session_id": "chat-decision",
                        "kind": "decision",
                        "label": "decision chat · PR #2246",
                        "url": "/conductor/chat-decision",
                        "open": true,
                    ],
                ],
            ]),
            "/api/v1/conductor/options": json(autopilotOptions),
            "/api/v1/conductor/epics/epic-1/autopilot-chat": json(epicOneSnapshot),
            "/api/v1/conductor/epics/epic-1/autopilot-chat/sessions": json([
                epicOneOpenEntry,
                epicOneClosedEntry,
            ]),
            "/api/v1/conductor/epics/epic-1/autopilot-chat/actions": json(epicOneActions),
            "/api/v1/conductor/epics/epic-2/autopilot-chat": json(epicTwoSnapshot),
            "/api/v1/conductor/epics/epic-2/autopilot-chat/sessions": json(epicTwoSessions),
            "/api/v1/conductor/epics/epic-2/autopilot-chat/actions": json(epicTwoActions),
            "/api/v1/conductor/sessions/sess-closed-1": json(epicPastSession),
            "/api/tracker/v1/items/epic-1/auto-drive-policy": json(epicOnePolicy),
            "/api/tracker/v1/items/epic-1/decisions": json(epicOneDecisions),
            "/api/tracker/v1/items/epic-2/auto-drive-policy": json(epicTwoPolicy),
            "/api/tracker/v1/items/epic-2/decisions": json(epicTwoDecisions),
            "/api/v1/runs": json([
                "window": "24h",
                "runs": [run, runTwo],
            ]),
            "/api/tracker/v1/repos": json([
                [
                    "id": "repo-1",
                    "org": "sample-org",
                    "name": "sample-app",
                ],
            ]),
            "/api/tracker/v1/projects": json([
                [
                    "id": "project-1",
                    "level": "project",
                    "key": "CND",
                    "title": "Conductor",
                    "status": "in_progress",
                    "tracker": "native",
                ],
            ]),
            "/api/tracker/v1/projects/project-1/roadmap": json([
                "epics": [epicOneRoadmap, epicTwoRoadmap, epicThreeRoadmap],
                "unplaced": unplacedFeatures,
            ]),
            "/api/tracker/v1/projects/project-1/items": json([
                "items": [epicOneItem, epicTwoItem, epicThreeItem],
                "total": 3,
            ]),
            "/api/tracker/v1/projects/project-1/items?level=task": json([
                "items": roadmapTasks,
                "total": roadmapTasks.count,
            ]),
        ]
    }
}

#endif
