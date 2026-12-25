## Context

Evidence: `conductor-ios` `origin/main` @ `79ee615`; `agentic-conductor` `origin/main` @ `00d216eee`; `chat-engine-py` `origin/main`. `AGENTS.md` and `V1_SPEC.md` bind this plan. The scaffold (HARN-4698) is on `main`. The plan of HARN-4700 (terminal screen and Session Inbox) is on `origin/specs/build-terminal-session-inbox` @ `e34aa80`, and this change builds on top of it (see D13).

**UI board.** None exists. The live policy of epic HARN-4692 (native iOS app) says `ui_design_board: waived` and `low_stakes_defaults: decide_and_log`: `item_updated` event `474ca306`, 2026-12-25T15:14:26Z, read directly because the daemon did not add the policy section to this run. The scaffold and HARN-4700 plans did the same. The look is therefore decided here, headed `[planner-decided, board waived]`.

**Server behaviour the client depends on** (`agentic-conductor` unless noted)

| Fact | Source |
|---|---|
| `GET /desk/decisions` answers `{filter_live, awaiting_brief, decisions: [...]}`, sorted by score. Each decision has `id`, `kind`, `card_kind`, `context`, `brief` (`context.lead`, `context.bullets`, `ask.question`, `ask.bullets`, `steps[{text, cmd}]`), `options[{id, label, consequences}]`, `recommendation`, `project{key}`, `members[{question, item{key, title}, gate{kind}}]`, `oldest_filed_at`, `chat` (`session_id`, `last_message_at`, `messages`, `turn_in_progress`) or null | `server/conductor_chat.py:1297`; fixture `frontend/evidence/scenarios/desk-decision-chat-running/desk-decisions.json` |
| `recommendation` is `{option_id, why}` for a group and a bare option id string for an ungrouped lead ask | `frontend/src/lib/desk-decisions.ts:408` |
| `POST /desk/decisions/{id}/answer` takes `{text (1–2000), option_id?}`, human only, and answers the decision view. Refusals are `{"detail": {"code", "message"}}`: `unknown_decision` 404, `group_answered` 409, `nothing_to_answer` 409, `unknown_option` 404, `option_required` 409, `effect_invalid` 422, `dag_cap_reached` 409, merge refusals | `conductor_chat.py:138,1340`; `persistence/decision_groups.py`; `server/hosts.py:387` |
| The web answer body: the operator's own words when typed, else the picked option's label; `option_id` is the picked option or null | `frontend/src/lib/desk-decisions.ts:1127` `answerBodyOf` |
| `GET /desk/decisions/{id}/chat` answers `{session}`: the open session, else the newest one, else null | `conductor_chat.py:1410` |
| `POST /desk/decisions/{id}/chat` opens the row only (201 `{session, started: true}`, or 200 with the open one). 409 `decision_answered`. The first send carries the brief | `conductor_chat.py:1465` |
| `POST /desk/decisions/{id}/chat/continue` reopens the newest closed chat: `{session, reopened}`. 404 `no_chat` | `conductor_chat.py:1446` |
| `GET /conductor/chats` answers `{chats: [{session_id, kind: main\|project\|decision, label, url, open}]}`, open Conductor chats, newest turn first | `server/role_messages.py:665`; `persistence/role_messages.py:923` |
| `POST /all/sessions` opens a new main chat and closes the open one. 201 session entry. 409 `turn_in_progress`, 409 `native_tracker_off` | `conductor_chat.py:836` |
| A session entry: `id`, `project_id`, `decision_id`, `number`, `status` (`open`/`closed`), `closed_reason`, `turns`, `opened_at`, `last_turn_at`, `closed_at`, and more | `chat/conductor.py:822` `_session_entry` |
| `GET /sessions/{id}` adds `messages`, `queued_messages[{id, text, created_at}]` and `turn_in_progress` | `conductor_chat.py:1534`; `chat/conductor.py:2425` |
| A user message is `{role: "user", text, operatorText, createdAt}`. An assistant message is `{role: "assistant", parts: [{type: "text", text}, ...], createdAt}`; other part types are tools and more | fixture `.../desk-decision-chat-running/session.json`; `persistence/repository.py:7908` |
| Old user messages may start with `Scope: ... Answer and order for this project only.\n\n`, which the web strips | `frontend/src/lib/conductor-chat.ts:423` |
| `POST /sessions/{id}/messages` takes `{message, send_id?}`. 200 is an NDJSON stream of the turn. 202 is `{queued_message, queued_messages}` while a turn runs. 409 `session_closed` | `conductor_chat.py:161,1541` |
| `send_id` makes a decision chat's first send idempotent: a retry with the same id joins the turn instead of starting a second | `conductor_chat.py:1620` (HARN-4407) |
| The turn runs on its own. Any number of readers can follow its log, so a client that drops the stream does not stop the turn | `chat-engine-py` `service/turn_log.py:12`, `service/turns.py:55` |
| `POST /sessions/{id}/stop` answers `{stopped, queued_messages}`; 409 `no_turn_in_progress` | `conductor_chat.py:1657` |
| The web polls a session every 3 s while a turn runs | `frontend/src/components/conductor/use-conductor-chat.ts:52` |

## Goals / Non-Goals

**Goals:** from the phone, read every waiting decision, answer it with one tap or with own words, ask Conductor about it in a follow-up chat, and chat with Conductor in any open chat or a new main chat.

**Non-Goals:** the Close ticket button; saving a rule with an answer; relaying a words-only answer to the chat when the server answers `option_required` (the server's message shows instead); the Your hands (foreground) and handled lists; images in chat; model, effort and harness pickers (server defaults apply); live token streaming (D5 polls instead); epic and lead chats; push notifications.

## Decisions

### Core package

**D1 [planner-decided, H3] The logic lives in `ConductorCore` as `@MainActor` classes with a `State` value and an `onChange` callback.** This copies `AppSessionCore` (`Session/AppSessionCore.swift`) and HARN-4700 D1. The app wraps each one in a small `ObservableObject`, as `AppSession` does. This is triage's A1 view-model choice: placing it in the core keeps it under `swift test` on Linux, as `AGENTS.md` asks.

```text
Sources/ConductorCore/
  Models/   DeskModels, ConductorChatModels
  Desk/     DeskCore
  Chat/     ChatThreadCore, ConductorChatsCore
App/
  Desk/       DeskModel, DeskListView, DecisionDetailView
  Conductor/  ConductorChatsModel, ConductorChatsView
  Chat/       ChatThreadModel, ChatThreadView, MessageText
```

Rejected: view models in `App/`, because no test would run them in CI.

**D2 [planner-decided, H3] Each core takes one `ConductorAPIClient` when it is made.** The app makes the models inside a view that has `.id(credentials)`, so new credentials make new models and no old answer reaches a new server. Each core also keeps a generation number, as `AppSessionCore` does, so an answer to an older load is dropped. Rejected: a client lookup on each call, because it spreads credential checks through every core.

**D3 [planner-decided, H3] Models decode leniently.**
- Only identifiers are required: decision `id`, option `id`, session `id`, chat ref `session_id`, queued message `id`. Every other field uses `decodeIfPresent` with a default (empty string, empty array, nil, false). Unknown fields are ignored. This follows `MobileCapabilities` in `Models/MobileSummary.swift`.
- Timestamps use `ConductorJSON`. An unreadable timestamp becomes nil, not a failure.
- `DeskRecommendation` decodes a bare string or an object (see the table above).
- `brief` decodes as nil when its `context` or `ask` is missing, as the web does; the decision still decodes.
- `DeskDecision.title`: `brief.ask.question`, else the first member's `question`, else `context`, else the first member item's title, else `"Decision"`.
- `ConductorMessage` has `role`, `text` and `toolCount`. For a user row, `text` is `operatorText`, else `text`, with the scope line removed. For an assistant row, `text` joins the `text` parts with a blank line, and `toolCount` counts parts whose `type` starts with `tool`. Rows with another role, or with no text and no tools, are dropped.
- A list whose shape is wrong fails as a whole with a decoding error, as the web does. Rejected: skipping bad rows, because a hidden decision is worse than an error line.

**D4 [planner-decided, H3] A send returns when the reply turns into a stream.** `HTTPTransport` gains `sendUntilStream(_:)`, with a protocol-extension default that calls `send`, so `StubTransport` keeps working.
- `URLSessionTransport` uses `session.bytes(for:)`. When the status is 200 and `Content-Type` starts with `application/x-ndjson`, it cancels the read and returns the status with an empty body. Any other reply is read in full.
- On Linux (`canImport(FoundationNetworking)`) it falls back to `send`, because `bytes(for:)` is not there. Only the Apple build sends messages for real.
- `ConductorAPIClient.sendConductorMessage` uses it and answers `.started` for 200, `.queued([QueuedMessage])` for 202, and throws the usual `ConductorAPIError` otherwise.

Rejected: reading the NDJSON stream for live text, because its line format is internal to the chat engine and a 15 s idle timeout on a quiet turn would read as a failure. Rejected: `send` as it is, because it would wait for the whole turn.

**D5 [planner-decided, A4] A chat polls every 3 s while its turn runs or its queue is not empty.** The interval copies the web (`use-conductor-chat.ts:52`). The poll starts after a send that started or queued, and when a read shows `turn_in_progress`. It stops when both are false, when the screen goes, and when the app leaves `.active`. On wake the thread reads once and restarts the poll if needed. A failed poll keeps the transcript and shows one error line; the next tick tries again.

**D6 [planner-decided, A1] Optimistic send.**

| Step | State |
|---|---|
| Send tapped | The text leaves the composer and shows as a pending user bubble. Send is disabled until the request answers. |
| `.started` | The bubble stays pending. Polling starts. The first read whose user-message count grew drops the bubble. |
| `.queued` | The bubble goes; the queue from the reply shows under the transcript as muted "Queued" rows. |
| Error | The bubble goes, the text returns to the composer when the composer is still empty, and one error line shows. |

The composer stays usable while a turn runs, because the server queues the message. This matches triage's A1 note and the web, which also queues (`conductor_chat.py:1608`).

**D7 [planner-decided, H3] `ChatThreadCore` has two sources.**
- `.session(id)` for a Conductor chat: read `GET /sessions/{id}`.
- `.decision(id)` for a Desk follow-up chat: read `GET /desk/decisions/{id}/chat`, then the session when one is named.

| Decision chat state | What the thread does |
|---|---|
| No session | Empty transcript; the first send calls `POST .../chat` and then sends into the new session |
| Open | As a Conductor chat |
| Closed | Read-only transcript with a "Continue chat" button that calls `.../chat/continue` and reloads |
| `decision_answered` on open | Error line "This decision is answered." and the composer is disabled |

The first send of a decision chat carries a `send_id` (a UUID). A retry of the same text after an error reuses it, so the server joins the turn instead of starting a second one. Any other text gets a new id. `Stop` calls `/stop` and reloads; `no_turn_in_progress` is ignored. A closed Conductor session is read-only with "This chat is closed."

**D8 [planner-decided, H3] `DeskCore` answers as the web does.**
- Each decision's draft is `picked` and `words`. `picked` starts at the recommended option when it names an existing option.
- The body is `answerBodyOf`: own words when not blank, else the picked option's label; `option_id` is the picked option or null. Nothing is sent when both are empty.
- Typing own words while the pick is still the seeded recommendation clears the pick, as the web does (`use-answer-draft.ts:115`). A tap on an option after that sets it again.
- Success removes the decision from the list and asks `AppSession` to refresh the summary, so the badge moves. A 404 `unknown_decision` or 409 `group_answered` also removes it and says "Already answered." Any other refusal keeps the draft and shows the server's message.
- One answer at a time per decision.

**D9 [planner-decided, A4] The Desk list loads on appear, on pull, on wake and after an answer.** No timer runs. The summary's `desk_waiting` badge and the list are the two views of the same data; a timer would cost battery for little gain. `awaiting_brief` above 0 shows a footer: "N more waiting for a brief".

**D10 [planner-decided, H3] `ConductorChatsCore` lists `GET /conductor/chats` in the server's order.** New Chat calls `POST /all/sessions` and opens the new session. When an open `main` chat exists, a dialog first says "Start a new main chat? The open main chat closes." A 409 shows the server's message. It loads on appear, on pull and on wake.

**D11 [planner-decided, H3] Error text.** Errors use `AppSessionCore.message(for:)`. Three codes get their own text: `session_closed` → "This chat is closed.", `decision_answered` → "This decision is answered.", `turn_in_progress` → "Conductor is still answering. Try again when it finishes."

### App

**D12 [planner-decided, A1] Markdown is rendered with Foundation's `AttributedString(markdown:options:)`, inline-only and keeping white space.** Bold, italics, code and links render; headings and lists stay as plain lines. A parse failure shows the plain text. Links open only for `http` and `https`, as in HARN-4700 D12. Rejected: a Markdown package, because Foundation covers inline Markdown and a new dependency needs a pin and review; full block Markdown, because it needs a custom renderer.

**D13 [planner-decided, H3] Gate.** HARN-4700 D14 splits `ServerGatedContent` into `ServerGate` (unpaired state) and `PlaceholderList` (placeholders). This change wraps the Desk and Conductor tabs in `ServerGate` and removes `DeskPanel` and `ConductorPanel`. `PlaceholderList` stays for Runs. If HARN-4700 lands with other names, the builder uses its gate view under its name.

**D14 [planner-decided, board waived] Desk list.** One list on `background`, `card` rows, 1 pt hairlines, 8 pt radius.

| Part | Look |
|---|---|
| Row line 1 | title, two lines at most |
| Row line 2 | monospaced and muted: project key, kind (`approval`, `question`, `work order`), age (`3h`, `2d`) |
| Row badge | amber `bubble` icon when the decision's chat has a turn running; muted when a chat exists |
| Tab | `.badge` with `desk_waiting` when above 0 |
| Empty | "Nothing waiting" with a muted check icon |
| Loading, first time | native progress view |
| Failed refresh | rows stay, one `InlineErrorLine` on top |

**D15 [planner-decided, board waived] Decision detail.** A scroll view pushed from the row.

| Section | Look |
|---|---|
| Header | title in `headline`; muted monospaced project key, kind and member ticket keys |
| Context | muted `lead`, then bullets; `context` text when there is no brief |
| Ask | question, then bullets |
| Steps | numbered; a `cmd` in a monospaced `elevated` block with a copy button |
| Options | one `card` row each: label, consequences as muted lines, radio mark; the recommended one has a `Recommended` pill and its `why` |
| Own words | `TextField`, vertical axis, 1 to 5 lines, placeholder "Or answer in your own words" |
| Send answer | full-width `borderedProminent`; disabled while nothing to send or sending; label "Send: <option label>" or "Send answer" |
| Chat | toolbar button `bubble.left` "Ask Conductor" opens the follow-up chat (D7) |
| Error | `InlineErrorLine` above Send |

After success the screen pops back to the list.

**D16 [planner-decided, board waived] Chat thread, shared by both tabs.**

| Part | Look |
|---|---|
| Operator bubble | right, `elevated`, 8 pt radius |
| Conductor text | left, no bubble, full width, Markdown (D12); `N tools used` muted line when `toolCount > 0` |
| Pending bubble | operator bubble at 60 % opacity |
| Working row | `ProgressView` and "Conductor is working…" muted, while a turn runs |
| Queued rows | muted, "Queued" label, text |
| Composer | bottom bar on `card`: `TextField` vertical axis 1 to 6 lines, 16 pt, and a send button `arrow.up.circle.fill` (44 pt); dictation is the keyboard's own |
| Toolbar | `Stop` while a turn runs |
| Closed | composer replaced by the closed text, and "Continue chat" for a decision chat |
| Scroll | to the bottom on open and when a message arrives, when the user was already at the bottom |

**D17 [planner-decided, board waived] Conductor list.** `card` rows: label, muted monospaced kind (`main`, `project`, `decision`). Toolbar `square.and.pencil` "New chat" and the gear. Empty: "No open chats" with a New chat button. Loading and failed states as D14.

## Visual Delta

No board image exists (waived, see Context). **Surfaces:** `background` for screens, `card` for rows, options and the composer bar, `elevated` for operator bubbles, command blocks and pills. **Shared parts:** `Theme`, `InlineErrorLine`, native controls, 44 pt touch targets, amber `needsYou` only for a running turn badge. **Removed:** the Desk "Waiting decisions" row, the Conductor "Chat engine" and "Status" rows, and those tabs' "not in this build" line.

The repo has no render recipe, and the build hosts have no simulator. The last phase compares the views with D14 to D17 by reading the code, and the pull request says that no render was made.

## Reuse

| Found | Use |
|---|---|
| `ConductorAPIClient` `makeRequest`, `perform`, `percentEncodedSegment`, `errorInfo` | extended with the new calls; a `post(path:body:)` helper shared with `createTerminal` |
| `HTTPTransport`, `URLSessionTransport` | extended with `sendUntilStream` (D4) |
| `ConductorJSON` | as it is |
| `AppSessionCore` | pattern copied (D1, D2); `message(for:)` reused (D11) |
| `MobileCapabilities` lenient decoding | pattern copied (D3) |
| `MobileDeskDecision` (summary preview) | left as is; the Desk list uses the full decision read |
| `ServerGate` (HARN-4700) | used for both tabs (D13) |
| `Theme`, `InlineErrorLine`, `countText` | as they are |
| `StubTransport`, `ControlledTransport`, `jsonResponse`, loopback server in `URLSessionTransportTests` | reused in tests |

Sibling views: the chat thread is one view used by the Desk and the Conductor tab (D16), not two copies. Searched `git grep -n -i "chat\|decision\|markdown" origin/main -- App Packages`: no chat or decision code exists beyond `MobileDeskDecision` and the placeholder panels.

## Tests

Unit tests only, in `ConductorCore`. No integration test is needed: the wiring is the client and the cores, and stub transports drive both. The `sendUntilStream` test uses the existing loopback server and is skipped on Linux.

Linux command:

```text
docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
```

## Size

About 26 files, under the 40-file cap. The estimate is about 2,200 lines with tests, inside the range where a split is a guideline. It stays one change because both tabs share the chat thread and its core; a split would ship the thread twice or leave the Desk without its chat. The core phases come first and are tested on their own.

## Risks / Trade-offs

- **R1** [HARN-4700 changes `RootTabView.swift` and `HTTPTransport.swift`] -> this ticket is blocked by HARN-4700, so the build starts from its merged code.
- **R2** [Polling shows a reply only when the turn writes it, so a long turn shows "working" with no partial text] -> accepted for this wave; the web shows the same on a reload.
- **R3** [A Desk list with no timer can be stale while open] -> pull to refresh, wake reload; a stale answer returns `group_answered`, which D8 handles.
- **R4** [App code compiles only in CI] -> push early, read the CI log, keep logic in the core.
- **R5** [Keyboard, scrolling, dictation and Markdown look have no automated proof] -> the pull request lists them for the operator's first sideload.
- **R6** [The server's answer shape may grow] -> lenient decoding (D3) ignores new fields.
