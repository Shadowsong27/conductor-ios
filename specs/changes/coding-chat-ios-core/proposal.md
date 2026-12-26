## Why

HARN-4738 asks for Native Coding Chat on iOS: free-form, resumable coding turns on claude,
agy and codex, with per-turn model, effort and Plan or Build, a streamed transcript, and a
one-tap hand-off to a Terminal. The server side is HARN-4734 (engine and hostd, Part 1) and
HARN-4735 (the `/api/v1/coding-chats` routes, Part 2). The app has no client for it.

The whole ticket is about 2,800 LOC with tests. Per directive rule 6 (complexity split) it
ships in two ordered parts:

- **Part 1 (this change):** the `ConductorCore` package work. Models, API client, NDJSON
  turn-stream reader, the list and thread state machines, the Markdown block splitter, and
  their Swift tests. No UI.
- **Part 2 (declared ticket, `blocked_by` HARN-4738):** the `App/` work. The default Coding
  tab, list, new-chat sheet, thread view, per-turn controls, collapsible tool cards,
  Markdown and code rendering, dictation, in-app alerts and the Terminal hand-off.

The build of Part 1 waits for HARN-4735 to merge, so its models copy the real wire shape
(design D1).

## What Changes

- New forward-compatible models for coding chats: the chat summary, the chat view with its
  transcript, the transcript parts (text, tool, compact), the active turn, the harness
  options, and the create, turn and open-terminal bodies.
- `MobileCapabilities` gains `codingChats` (`coding_chats`, default `false`).
- `HTTPTransport` gains a line-streaming call for NDJSON. `URLSessionTransport` serves it
  from a long-idle session. A default implementation keeps every other transport and the
  Linux tests working.
- `ConductorAPIClient` gains the coding-chat calls: list, options, create, get, start turn,
  stream turn, stop, open terminal and close.
- New `CodingTurnStream`: decodes contract stream lines (`meta`, `text`, `tool`,
  `tool_result`, `compact`, `done`, `error`) and folds them into a live assistant message.
- New `CodingChatThreadCore`: load, send a turn with per-turn options, follow the stream,
  stop, close, open the terminal, and resync on foreground.
- New `CodingChatsCore`: list, create, close, and unseen-reply tracking for alerts.
- New `MarkdownBlocks`: splits a reply into paragraph and fenced code blocks.
- Swift unit tests for each new behaviour. CI is unchanged: it already runs `swift test` on
  `macos-15`.

## Impact

- Code: `Packages/ConductorCore/Sources/ConductorCore/` (models, networking, chat) and its
  tests. No `App/` file changes in this part.
- API consumed (read only, defined by HARN-4735): `/api/v1/coding-chats` and its sub-routes,
  the contract turn stream, and `capabilities.coding_chats` on `/api/v1/mobile/summary`.
- No server code. Terminals and the Conductor chat are untouched.
