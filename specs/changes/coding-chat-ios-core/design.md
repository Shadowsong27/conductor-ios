## Context

HARN-4738 (epic HARN-4731) asks for Native Coding Chat on iOS against `/api/v1/coding-chats`
"per design.md D9 on specs/coding-chat-engine-turns". Triage routed it to plan with four
choices: tab placement and default selection, the transcript and tool-card model, the stream
reconnect and resync strategy, and the fixture shape while HARN-4735 is unbuilt.

Facts are read at `conductor-ios origin/main @ f16b329`, `agentic-conductor origin/main @
c17f28840` and branch `specs/coding-chat-engine-turns @ 5b4d8e56c`, and `chat-engine-py
origin/main @ 99793e9`.

**Server contract (not built yet).**

- HARN-4734 Part 1 (engine, hostd) is planned on `specs/coding-chat-engine-turns`. Its D9
  records Part 2's decisions. HARN-4735 is Part 2, the daemon routes. It is open and
  `blocked`, with no plan yet.
- D9 fixes these points:
  - Routes: list, create, get with transcript, turns, stop, open-terminal and delete.
  - Status `idle|running|closed`, derived on the server.
  - Harness names `claude|agy|codex`. Per-turn model, effort and mode are stored on the row.
  - The turns route answers 202 with `turn_id` and the contract stream path
    (`/api/v1/coding-chats/{id}/chat-turns/...`).
  - The transcript is the stored message rows as `ChatSessions` writes them, plus
    `active_turn` and `error`.
  - The mobile capability is `coding_chats: true`. Push is a `coding_chat_turn` webhook.
- D9 does not fix JSON field names, the options source or the open-terminal answer body.
- The contract stream route is `{base}/chats/{chatId}/turns/{turnId}/stream`. It answers
  `application/x-ndjson` (`agentic-conductor src/conductor/chat/backend.py:685-747`).
- Each turn log replays from its first line on every follow (`chat-engine-py
  src/chat_engine/service/turn_log.py:43-53`).
- Projected stream events (`chat-engine-py src/chat_engine/contract.py:28-110`, trimmed by
  `agentic-conductor src/conductor/chat/contract.py`):
  - `meta{model}`, `text{text}`, `compact{trigger}`
  - `tool{id,name,path?}`, `tool_result{id,isError}`
  - `done{sessionId,result,isError}`, `error{message,code?}`
  - `queued`, `action`, `action_result`
- Stored rows (`chat-engine-py src/chat_engine/service/messages.py:154-240`):
  - user `{role,text,operatorText,createdAt}`
  - assistant `{role,parts,createdAt}`. Parts are `text{text}`, `tool{id,name,isError,path?,
    input?,card?,resultChars?}` and `compact{trigger,createdAt}`.
  - The assistant row is written only when the turn ends. So live progress needs the stream.

**App today.**

- `ChatThreadCore` polls a Conductor session every 3 s during a turn. It uses generation
  counters against stale reads, `activate`/`deactivate`/`wake`, and an injected `sleep`
  (`Packages/ConductorCore/Sources/ConductorCore/Chat/ChatThreadCore.swift:147-190,
  199, 433`).
- `ConductorMessage` keeps only text and a tool count (`Models/ConductorChatModels.swift:192`).
- Lenient decoding helpers live in `Models/LenientDecoding.swift:56-80`.
- `HTTPTransport` has `send` and `sendUntilStream`. The latter drops an NDJSON body
  (`Networking/HTTPTransport.swift:18-80`). Its session idles out after 15 s (`:40`).
- `MobileCapabilities` decodes each flag with a `false` default (`Models/MobileSummary.swift:119-146`).
- `RootTabView` has Terminals, Desk, Conductor and Runs tabs (`App/RootTabView.swift:9-68`).
- `TerminalRoute` opens a terminal by target (`App/Terminals/TerminalScreenModel.swift:6`).
- CI runs `swift test` and an unsigned simulator build on `macos-15` (`.github/workflows/ci.yml`).

## Goals / Non-Goals

**Goals:**
- Typed, lenient models for every coding-chat body the app reads or sends.
- A client for every coding-chat route, and a line stream for the turn stream.
- A thread core that streams a live turn, survives a dropped stream and resyncs on foreground.
- A list core with create, close and unseen-reply state for alerts.
- A pure Markdown block splitter for Part 2's renderer.
- Unit tests for each new behaviour.

**Non-Goals:**
- Any `App/` view (Part 2, declared ticket). Any server code.
- Remote push to the phone. The server's `coding_chat_turn` webhook (HARN-4735) delivers it
  through the existing ntfy or Discord route. The app adds nothing for it.
- Changes to the Conductor chat (`ChatThreadCore`, `ConductorMessage`, `MessageText`) or to
  Terminals.
- Image attachments in coding turns.

## Decisions

### D1 [planner-decided, H3] The build waits for HARN-4735; fixtures copy its real responses
The hand-off declares `blocked_by HARN-4735`. Task 1.1 reads the merged HARN-4735 routes in
the read-only `agentic-conductor` checkout. It aligns every path, field name and status code
below to them. Test fixtures copy the merged route's own response shapes.

The names in this design are derived from D9 and the idea-capture routes
(`agentic-conductor src/conductor/server/idea_capture.py:126-245`). Where the merged code
differs, the merged code wins. Task 1.1 records each change in the PR body. If HARN-4735
drops a route this design needs, the builder stops with `needs_input`.

Rejected:
- Building now against guessed names. Every mismatch would cost a follow-up PR, and
  forward-compatible decoding would hide a missing field as an empty value.
- Waiting to plan until HARN-4735 is planned. The iOS decisions here do not depend on its
  field names, and the build gate holds the code back anyway.

### D2 [planner-decided, H3] Models: one file, lenient, transcript parts kept typed
New `Models/CodingChatModels.swift`. Each `init(from:)` uses the lenient helpers, as
`ConductorSessionEntry` does. Only `id` is required. Lists decode through
`[FailableDecodable<T>]`, so one bad row drops alone.

| Type | Fields (wire name) |
|---|---|
| `CodingHarness` | enum `claude`, `agy`, `codex`, `unknown(String)` |
| `CodingMode` | enum `build`, `plan`; an unknown value decodes as `build` |
| `CodingChatStatus` | enum `idle`, `running`, `closed`, `unknown(String)` |
| `CodingChatSummary` | `id`, `label`, `harness` (`coding_harness`), `model`, `effort`, `mode`, `repoId`, `cwd`, `worktreePath`, `sessionId`, `status`, `lastPreview`, `createdAt`, `updatedAt`, `lastTurnAt`, `closedAt` |
| `CodingChatView` | the summary fields + `messages: [CodingMessage]`, `activeTurn: CodingActiveTurn?`, `error: String?` |
| `CodingActiveTurn` | `turnId`, `state`, `streamPath` |
| `CodingMessage` | `role` (`user`/`assistant`), `text` (user: `operatorText` first, else `text`), `parts: [CodingPart]`, `createdAt` |
| `CodingPart` | enum `text(String)`, `tool(CodingToolCall)`, `compact(trigger)`; an unknown type is dropped |
| `CodingToolCall` | `id`, `name`, `path`, `isError`, `isFinished`, `inputSummary`, `resultChars` |
| `CodingChatOptions` | `harnesses: [CodingHarnessOption]`; each has `harness`, `chatReady`, `models: [{model, efforts}]` |
| `CodingChatCreate` | `label?`, `harness`, `model?`, `effort?`, `mode`, `repoId?`, `cwd?`, `worktree` |
| `CodingTurnRequest` | `message`, `model?`, `effort?`, `mode?` |
| `CodingTurnStarted` | `turnId`, `streamPath` |

- `inputSummary` is a short display string. It is taken from `card` (a string map) when
  present, else from `input` (`command`, `file_path`, `path`, `pattern` or `url`, in that
  order), else `""`. It holds no full tool input, so a large edit body never sits in state.
- A tool part from a stored row has `isFinished = true`, because the row is written at turn
  end. A live tool has `isFinished` false until its `tool_result` arrives.
- `MobileCapabilities` gains `codingChats` (`coding_chats`) with the same `false` default.

Rejected:
- Reusing `ConductorMessage`. It flattens parts to text plus a count, and the ticket needs
  collapsible tool calls.
- A new card schema. D9 says no new card schema.

### D3 [planner-decided, H3] Line streaming on `HTTPTransport` with a default
`HTTPTransport` gains `func lines(_ request: URLRequest) async throws -> HTTPLineStream`.
`HTTPLineStream` holds `statusCode`, `headers` and `lines: AsyncThrowingStream<String, Error>`.

- The protocol extension gives a default: it calls `send`, splits the body on `\n` and yields
  each non-empty line. So `StubTransport`, Linux and every existing transport work unchanged.
- On Apple platforms `URLSessionTransport` uses `session.bytes(for:)` and `bytes.lines`. A
  second `URLSession` serves it, with `timeoutIntervalForRequest = 300`. Long tool calls send
  no bytes for minutes, and the 15 s request timeout would cut them.
- A non-2xx status reads the whole body. The client then maps it through `verifyStatus`, as
  today.
- Cancelling the consuming task cancels the bytes task.

Rejected:
- Polling the chat view, as `ChatThreadCore` does. The assistant row is written only at turn
  end, so a poll shows nothing until the turn is over.
- A WebSocket. The server offers none for chat turns.

### D4 [planner-decided, H3] Client calls, kept in `ConductorAPIClient.swift`
The new methods go in the existing file. `makeRequest` and `sendTransport` are `private`
(`ConductorAPIClient.swift:305, 360`), and an extension in another file could not reach them.

| Method | Route (D9 names, aligned by task 1.1) |
|---|---|
| `codingChats()` | `GET /api/v1/coding-chats` |
| `codingChatOptions()` | the options source HARN-4735 ships |
| `createCodingChat(_:)` | `POST /api/v1/coding-chats` |
| `codingChat(id:)` | `GET /api/v1/coding-chats/{id}` |
| `startCodingTurn(chatId:_:)` | `POST /api/v1/coding-chats/{id}/turns`, 202 → `CodingTurnStarted` |
| `codingTurnStream(path:)` | `GET <streamPath>` → `AsyncThrowingStream<CodingTurnEvent, Error>` |
| `stopCodingTurn(chatId:)` | `POST .../stop`; 409 `no_turn_in_progress` is not an error |
| `openCodingChatTerminal(chatId:)` | `POST .../open-terminal` → `TerminalRecord` |
| `closeCodingChat(id:)` | `DELETE /api/v1/coding-chats/{id}` |

- `codingTurnStream(path:)` accepts only a path that starts with `/api/v1/coding-chats/`.
  Any other value is refused as `ConductorAPIError.unexpectedResponse`. So a server value
  cannot send the bearer token to another path or host.
- Every id is passed through `percentEncodedSegment`.
- `codingChatOptions()` answers `nil` on 404. The core then offers the chat's own stored
  model and effort only.

### D5 [planner-decided, H3] `CodingTurnStream`: decode and fold, pure
New `Chat/CodingTurnStream.swift` has two parts.

- `CodingTurnEvent`: decodes one NDJSON line. The cases are `meta(model)`, `text`,
  `tool(id, name, path)`, `toolResult(id, isError)`, `compact(trigger)`,
  `done(sessionId, isError, result)`, `error(code, message)` and `other`. A bad line is
  `other`, never a thrown error.
- `LiveTurn`: a value type that folds events into one assistant `CodingMessage`. It copies
  the store's rules (`messages.py:154-217`):
  - consecutive text merges;
  - each tool is a part;
  - a result marks its tool finished, with its `isError`;
  - an error message, or the result of an `isError` done, becomes its own text part.

  `LiveTurn.isEnded` is true after `done` or `error`.

The fold matches the stored row, so the live message and the reloaded transcript render the
same.

### D6 [planner-decided, H3] `CodingChatThreadCore`: stream, then reload; resync by replay
New `Chat/CodingChatThreadCore.swift`. It copies `ChatThreadCore`'s public shape:
`State`, `onChange`, `activate`, `deactivate`, `wake`, generation counters and an injected
`sleep`.

State:
- `chat: CodingChatSummary?`, `messages`, `liveTurn: LiveTurn?`, `pendingText`
- `turnOptions` (model, effort, mode for the next turn), `options: CodingChatOptions?`
- `isLoading`, `isSending`, `isStopping`, `error`, `openedTerminal: TerminalRecord?`

Flow:
1. **activate / wake.** `GET` the chat view and apply it. If `active_turn` has a
   `streamPath`, follow it. The log replays from its first line (`turn_log.py:43`), so the
   core starts from an empty `LiveTurn` each time. Nothing is lost and nothing doubles.
2. **send.** The text must be non-empty, the chat not `closed`, and no turn running.
   - Set `pendingText`, then `POST` the turn with `turnOptions`.
   - On 202, follow `streamPath`.
   - On a refusal, restore the composer and show the error. 409 `turn_in_progress` triggers a
     reload, which re-attaches.
3. **follow.** Feed each event to `liveTurn`. When the stream ends, reload the view: the
   stored rows replace `liveTurn`, and `chat.sessionId` updates.
   - If the stream throws (network drop, timeout), wait `retryDelay` (2 s, injected
     `sleep`), then reload. Reloading re-attaches while the turn still runs.
   - After 3 failed reloads in a row, show the error and stop.
   - Only one follow task runs. A new follow bumps a generation, and the old task exits.
4. **deactivate.** Cancel the follow task. The turn runs on without a client (D9).
5. **stop.** Call `stopCodingTurn`, then reload.
6. **close.** Call `closeCodingChat`, then reload. The chat becomes read-only.
7. **openTerminal.** Call `openCodingChatTerminal` and set `openedTerminal`. Part 2 pushes a
   `TerminalRoute(target: .conductor(id: record.id), ...)` and clears it.
8. **turnOptions.** Seeded from the chat's stored model, effort and mode on first load.
   - A model change keeps the effort when the new model offers it. Otherwise it takes
     `medium` when offered, else the first effort, else `""`. This copies D9's defaulting.
   - The options are sent with every turn. The server stores them first (D9).

Rejected:
- Appending the live message to `messages` and skipping the reload. A reload gives the
  stored truth, including `sessionId` for the Terminal hand-off and a final `error`.
- A resume-from-offset stream. The server has none, and the replay is cheap.

### D7 [planner-decided, H3] `CodingChatsCore`: list, create, unseen
New `Chat/CodingChatsCore.swift`, shaped like `ConductorChatsCore`. It holds `load`,
`create(_:) -> CodingChatSummary`, `close(id:)`, and `options` loaded once.

- **Unseen replies.** `markSeen(id:)` stores the chat's `lastTurnAt` in an injected
  `PreferenceStore` (`Settings/AppPreferences.swift:3`). All marks sit in one dictionary
  under the key `codingChat.seen` (id → ISO-8601 time).
- `unseenCount` counts the chats that are not `running` and whose `lastTurnAt` is later than
  the stored mark. A chat seen for the first time is marked at load, so an old chat does not
  alert.
- Part 2 shows the count as the tab badge and a row dot. This is the "alerts" of the ticket
  in the app. The phone's lock-screen alert is the server webhook (Non-Goals).

### D8 [planner-decided, H3] `MarkdownBlocks`: fences out, inline Markdown left to the view
New `Chat/MarkdownBlocks.swift`. `MarkdownBlocks.split(_:) -> [MarkdownBlock]` gives
`paragraph(String)` or `code(language: String?, text: String)` blocks.

- A fence is a line starting with ``` or ~~~. It closes on the same marker.
- An unclosed fence runs to the end. A live reply is often mid-fence.
- Part 2 renders a paragraph with the inline `AttributedString` Markdown that `MessageText`
  already uses (`App/Chat/MessageText.swift:25`), and a code block in a monospaced,
  horizontally scrolling box.
- It lives in the core, so `swift test` covers it on Linux.

Rejected:
- A third-party Markdown package. AGENTS.md keeps the core free of extra dependencies, and
  SwiftUI's inline Markdown covers paragraphs.
- Full block Markdown (`.full` syntax). SwiftUI `Text` drops its block structure, so code
  blocks would still need splitting.

### D9 [planner-decided, H3] Part 2 decisions, recorded for its planner
- **Tab placement.** A new first tab, "Code" (SF Symbol `chevron.left.forwardslash.chevron.right`),
  selected at launch (operator ruling 1B in the epic policy). Terminals, Desk, Conductor and
  Runs keep their order after it.
- **Absent capability.** While `summary` is nil, the tab shows a loading state. When
  `capabilities.codingChats` is false, it shows a `ContentUnavailableView` ("Coding Chat is
  not on this server yet") with an "Open Terminals" button that selects the Terminals tab.
  It makes no coding-chat request.
- **Transcript.** User messages as right bubbles, as `ChatThreadView` does. Assistant text
  through `MarkdownBlocks`. Each tool part is a collapsed one-line card (name, `path` or
  `inputSummary`, a running spinner or a red failed mark). A tap expands it to the full name,
  the summary and the result size.
- **Per-turn controls.** A compact bar above the composer: model menu, effort menu and a
  Plan/Build segmented control. The harness is fixed at create (D9 of HARN-4734).
- **Dictation.** The composer is a multi-line `TextField`, so the system keyboard dictation
  works. A mic button runs on-device `SFSpeechRecognizer` dictation into the composer. This
  needs `NSSpeechRecognitionUsageDescription` and `NSMicrophoneUsageDescription` in
  `project.yml`.
- **Terminal hand-off.** A toolbar "Open in Terminal" button. It is enabled when the chat has
  a `sessionId` and no turn runs. It pushes `TerminalScreen` for the returned record.
- The UI design board is waived by epic policy. Part 2 records its look as `[planner-decided,
  board waived]` choices, from the existing `ChatThreadView` and `Theme`.

## Reuse

Search terms: `coding`, `Coding`, `ndjson`, `bytes(for`, `lines`, `Markdown`,
`AttributedString`, `PreferenceStore`, `FailableDecodable`, `TerminalRecord`,
`capabilities`, `ChatThreadCore`, `ConductorChatsCore`. There were no `coding` hits in the
app.

| Symbol | Where | Use |
|---|---|---|
| `ChatThreadCore` lifecycle, generations, injected sleep | `Chat/ChatThreadCore.swift` | pattern copied into `CodingChatThreadCore`; file left as-is (D6) |
| `ConductorChatsCore` | `Chat/ConductorChatsCore.swift` | pattern copied into `CodingChatsCore`; left as-is (D7) |
| `ConductorMessage` | `Models/ConductorChatModels.swift:192` | left as-is; too lossy for tool cards (D2) |
| lenient helpers, `FailableDecodable`, `trimmedNonEmpty` | `Models/LenientDecoding.swift` | reused (D2) |
| `MobileCapabilities` | `Models/MobileSummary.swift:119` | extended with `codingChats` (D2) |
| `HTTPTransport`, `URLSessionTransport` | `Networking/HTTPTransport.swift` | extended with `lines` and a default (D3) |
| `ConductorAPIClient` helpers | `Networking/ConductorAPIClient.swift` | extended with the coding calls (D4) |
| `TerminalRecord` | `Models/TerminalModels.swift` | reused as the open-terminal answer (D4) |
| `PreferenceStore` | `Settings/AppPreferences.swift:3` | reused for the seen marks (D7) |
| `conductorErrorMessage` | `Models/ConductorErrorText.swift` | reused for error text |
| `StubTransport` | `Tests/ConductorCoreTests/TestSupport.swift:11` | reused; the `lines` default needs no change |
| `MessageText.attributedText` | `App/Chat/MessageText.swift:25` | left as-is; Part 2 reuses it for paragraphs (D8) |

Sibling views: this part has no views. Part 2 checks `ChatThreadView` for a shared bubble and
composer primitive.

## Risks / Trade-offs

- **R1** HARN-4735's merged names differ from D2 and D4. -> D1: the build waits, task 1.1
  aligns them, and the fixtures copy the merged responses.
- **R2** A stream reader holds a 300 s idle timeout. A dead server hangs a follow for up to
  5 min. -> `deactivate` cancels it. `wake` re-follows from a fresh view. The reload after a
  timeout re-attaches.
- **R3** The registry may drop a finished turn, so a late follow gets 404. -> A 404 on the
  stream is treated as "ended": reload the view, which has the stored rows.
- **R4** `FoundationNetworking` on Linux has no `bytes(for:)`. -> The default `lines`
  (buffered) serves Linux. Only tests run there.
- **R5** Seen marks grow by one entry per chat. -> A successful load prunes the dictionary to
  the listed ids.
