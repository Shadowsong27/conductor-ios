# Design: coding-chat-controls-and-queue (HARN-4957)

iOS citations are at `conductor-ios` `origin/main @ abca474`. Server citations are at `agentic-conductor`
`origin/main @ 5e56f6bdd` and `chat-engine-py` `origin/main` (read-only sibling checkouts).

## Context

- **Approved board.** `docs/design/ios-ux-overhaul.html`, board commit `c94dcb72` on
  `docs/ios-ux-overhaul-board`. `git diff origin/main origin/docs/ios-ux-overhaul-board -- docs/design` is
  empty, so the board on `main` is the approved one. It is an HTML board with no PNG files. The regions this
  ticket owns:
  - context ring pill in the thread nav bar: CSS lines 220-227, markup lines 1055-1061;
  - queued follow-up cards: CSS lines 377-397, markup lines 664-671, behaviour lines 1137-1166;
  - composer with Stop + send and the model pill: CSS lines 399-436, markup lines 831-848;
  - Model & Effort sheet: lines 883-913; Context sheet: lines 915-939 (CSS `.ctx-bar-*` 546-549);
  - the New Coding Chat sheet's "Model & Effort" row: lines 960-964;
  - shared sheet chrome: CSS lines 519-545 (`--popover` surface, `.model-card`, `.model-card.active`).
- **Server wire (merged, HARN-4909).**
  - `GET /api/v1/coding-chats/options` returns `options_payload(...)` with `defaults=False`
    (`src/conductor/chat/coding.py:777-797`, `src/conductor/server/chat.py:215-251`):
    `{harnesses: [{harness, chat_ready, models: [{model, efforts}]}], models, efforts}`. No model display name
    or description is on the wire. `CodingChatOptions` already decodes this shape
    (`Models/CodingChatModels.swift`, `CodingChatOptions`).
  - Every chat view carries `usage`: `null` until a turn reports usage, else
    `{input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, cost_usd, context_tokens,
    context_window}`; `cost_usd`, `context_tokens` and `context_window` may each be `null`
    (`src/conductor/chat/coding.py:311-337`, `src/conductor/chat/session.py:431-485`).
  - `GET /coding-chats/{id}` adds `queued_messages: [{id, text, created_at, updated_at}]`
    (`server/coding_chats.py` `get_coding_chat`; `chat_engine/service/queue.py:29-36`).
  - `POST .../turns` answers 202 either with a started turn `{turn_id, chat_id, state, stream}` or, while a turn
    runs, `{chat_id, state: "queued", queued_message, queued_messages, turn_id, stream}`
    (`server/coding_chats.py:414-436`, `671-688`). A queued send whose `mode` differs from the chat's mode is
    refused 409 `turn_in_progress`; `mode` is deprecated and may be omitted (module docstring, lines 17-19).
  - `POST .../compact` answers 202 with a started turn; a running turn answers 409 `turn_in_progress`; it never
    queues (`server/coding_chats.py:690-708`).
  - `POST .../stop` answers `{stopped, queued_messages}`: the messages it took off the queue "so the client can
    put them back in the composer" (`server/coding_chats.py:710-731`).
  - `DELETE .../queue/{message_id}` answers 204 with no body; an unknown id answers 404
    `queued_message_not_found`. `GET .../queue` answers `{queued_messages}`
    (`chat_engine/fastapi/queue_routes.py:56-110`).
  - When a turn ends the server flushes the queue as one new turn. The thread core already handles that: after a
    stream ends `runFollow` reloads the view and follows any new `active_turn`
    (`Chat/CodingChatThreadCore.swift`, `runFollow`).
- **iOS today.**
  - Options: `CodingChatsCore.loadOptions(chatId:)` (`Chat/CodingChatsCore.swift:116`) calls
    `client.codingChatOptions(chatId:)`, which reads a whole chat view for its `options`
    (`Networking/ConductorAPIClient.swift:219-228`). `NewCodingChatSheet.loadInitialData` passes the first listed
    chat (`App/Coding/NewCodingChatSheet.swift:292-300`), so with no chats the sheet has no catalogue.
  - Model and effort in the thread: two `Menu`s in `controlsBar` (`App/Coding/CodingChatThreadView.swift:328`,
    `365`, `385`); the core's `selectModel` keeps or defaults the effort (`CodingChatThreadCore.swift:159`).
  - New chat: `modelSection` with two `Picker`s (`NewCodingChatSheet.swift:193`).
  - Composer: `canSend` is false while a turn runs (`CodingChatThreadCore.swift:81-86`), and `composerRow` swaps
    the send button for the Stop button (`CodingChatThreadView.swift:430-475`).
  - `stopCodingTurn` drops the stop answer (`ConductorAPIClient.swift:306-323`, private `CodingStopResponse`).
  - `perform` refuses a body that is not JSON (`ConductorAPIClient.swift:485-496`), so a 204 cannot go through it.
  - Usage: not decoded anywhere.
- **Snapshots.** `UITests/ScreenshotTests.swift` captures 9 screens per theme plus
  `catppuccin-frappe-switched-nord-code-chats` = 19 PNG files; `.github/workflows/ci.yml` lists the screens and
  prints "of 19"; `AGENTS.md` says "19 named PNG files". `FixtureTransport.send` answers by URL path only
  (`App/UIFixtures.swift:16-22`), whatever the method.
- **Sibling HARN-4950** (started, branch `feat/harn-4950-herdr-resume-existing`) rewrites
  `NewCodingChatSheet.swift`, still calls `loadOptions(chatId:)` from it, and raises the screenshot count to 21.
  It is not a dependency (conductor-ops DR7): this change reads only the merged standalone
  `GET /api/v1/coding-chats/options` route and the existing New Chat view, and consumes no discovery or
  resume output of HARN-4950. The two only share files. See D12 for the rebase rule.

## Goals / Non-Goals

**Goals:**
- Model & Effort pill + bottom sheet in the thread, fed by the options catalogue; the same sheet from the New
  Coding Chat sheet, fed by `GET /api/v1/coding-chats/options`.
- `usage` decoded in ConductorCore; context ring pill; Context sheet with a working Compact button.
- Composer active while a turn streams, separate Stop; queue via `POST /turns`; queued cards with a "Queued"
  pill and × via `DELETE /queue/{message_id}`; Stop returns queued texts to the composer.
- Unit tests for options, usage, compact and the queue lifecycle; three new screenshots per theme.

**Non-Goals:**
- Editing a queued message (`PATCH .../queue/{id}`). The board has only remove.
- The "Open in Terminal" button's look: it stays as it is.
- Any server change. The Conductor (operator) chat screen.
- Harness selection inside the Model & Effort sheet: the harness stays a New Coding Chat choice.

## Decisions

### D1 [planner-decided, H3] Options without a chat

- `ConductorAPIClient.codingOptions() async throws -> CodingChatOptions` reads
  `GET /api/v1/coding-chats/options`. `codingChatOptions(chatId:)` is removed; its only caller is
  `CodingChatsCore.loadOptions` (`git grep codingChatOptions origin/main` lists the core and tests only).
- `CodingChatsCore.loadOptions(forceRefresh: Bool = false)` drops the `chatId` parameter and calls
  `codingOptions()`. The rest of its retry rules stay (a failure leaves `hasRequestedOptions` false so the next
  open retries). `CodingChatsModel.loadOptions` follows. `NewCodingChatSheet.loadInitialData` calls
  `loadOptions(forceRefresh: true)` unconditionally, not only when a chat is listed.
- The thread keeps using `view.options` from its chat view (`applyView`, `CodingChatThreadCore.swift:331`): it
  already arrives with the chat, so no second request.

Rejected: (a) keeping `codingChatOptions(chatId:)` as a fallback: a dead path once the route exists; the server
has served `/options` since HARN-4909. (b) Loading options in the thread from `/options`: a second request for
data the view already carries.

### D2 [planner-decided, H3] One shared Model & Effort sheet

New `App/Coding/ModelEffortSheet.swift`:

```swift
struct ModelEffortSheet: View {
    let models: [CodingModelOption]
    let selectedModel: String
    let selectedEffort: String
    let onSelectModel: (String) -> Void
    let onSelectEffort: (String) -> Void
}
```

- Presented with `.sheet` + `.presentationDetents([.medium, .large])` + `.presentationDragIndicator(.visible)`,
  background `Theme.popover` (board `.sheet`, `background: var(--popover)`). Header: "Model & Effort" title
  (`.headline`) and a "Done" button that dismisses.
- One card per model (board `.model-card`): `Theme.card` fill, 1 pt `Theme.border`; the selected card has a
  `Theme.primary` border, a `Theme.primary.opacity(0.10)` tint over `Theme.card` and a trailing `checkmark` in
  `Theme.primary`. Title: the model id, `.subheadline.weight(.semibold)`. Subtitle (`.caption`,
  `Theme.mutedForeground`): the model's efforts joined with " · " (for example "low · medium · high"), or
  "No effort setting" when the list is empty. Each card is a 44 pt+ button.
- "Effort" section header and a `Picker(.segmented)` of the selected model's efforts, each capitalised for
  display and sent raw. Hidden when that model offers no efforts.
- Thread: `CodingChatThreadView` holds `@State showModelSheet`; the sheet gets
  `models = options.option(for: chat.harness)?.models ?? []` and calls the existing `model.selectModel` /
  `model.selectEffort`. The core's `selectModel` already keeps a still-offered effort or falls back
  (`defaultEffort`). Copied pattern: the menus' inputs at `CodingChatThreadView.swift:357-363`.
- New chat: `modelSection` becomes one row button (board lines 960-964): model id in semibold, "Effort: <effort>"
  below in `.caption` `Theme.mutedForeground`, trailing `chevron.right`. It presents `ModelEffortSheet` with
  `draft.selectModel` / `draft.selectEffort`. With no models for the harness, the existing help text stays.

Rejected: (a) two separate sheets (thread and new chat): the ticket says "reused in NewCodingChatSheet", and the
sheet is a same-repo, position-agnostic primitive (A2 rule in the planner definition). (b) A hard-coded
model-name and description table to match the board's "Claude Opus 4.6 / Deep architecture…" text: the server
sends only ids (`options_payload`), and a client table goes stale with every model change. The card keeps the
board's two-line layout with wire data; the different subtitle text is a kept difference, written in
`## UI evidence`.

### D3 [planner-decided, H3] The model pill

`controlsBar` (`CodingChatThreadView.swift:328`) replaces `modelMenu` + `effortMenu` with one `ModelPill` button
(private view in the thread file), board `.model-pill`: capsule, 30 pt visual height inside a 44 pt hit area,
`Theme.card` fill, 1 pt `Theme.border`. Content: the model id (`.caption.weight(.medium)`, `Theme.foreground`,
one line, middle truncation, max width 150 pt), then the effort tag when not empty (monospaced `.caption2`,
`Theme.primary` on `Theme.primary.opacity(0.14)`, 4 pt corner), then `chevron.down` in
`Theme.mutedForeground`. Accessibility label "Model and effort". Disabled when the harness has no models.
The "Hide keyboard" button stays trailing as it is.

### D4 [planner-decided, H3] Usage model and text

`Models/CodingChatModels.swift` adds:

```swift
public struct CodingChatUsage: Sendable, Equatable, Decodable {
    public let inputTokens: Int, outputTokens: Int, cacheReadTokens: Int, cacheWriteTokens: Int
    public let costUSD: Double?
    public let contextTokens: Int?
    public let contextWindow: Int?
    public var contextFraction: Double?   // tokens >= 0 and window > 0 → min(1, tokens / window), else nil
    public var contextPercent: Int?       // (fraction * 100).rounded(), else nil
    public var cacheHitPercent: Int?      // cacheRead / (input + cacheRead + cacheWrite), rounded; nil when 0
}
```

Decoded leniently (snake_case keys; missing token counts are 0, the server's own rule in
`SessionUsage.from_totals`). `CodingChatSummary` gains `public let usage: CodingChatUsage?` via `lenientDecode`,
so a missing or malformed `usage` is `nil` and never fails the chat.
- `contextPercent` rounds like Conductor Web (`Math.round(tokens / window * 100)`,
  `frontend/src/components/usage-chats-page.tsx:106-109`).
- Cache hit: Anthropic reports `input_tokens` without the cached part, so the prompt total is
  input + cache read + cache write and the hit share is cache read over that total. The board shows the figure
  ("Cache hit 78%") but no formula; this is the standard reading of those three fields.

New `Chat/CodingUsageText.swift` (pure, tested):
- `tokens(_ n: Int) -> String`: `< 1_000` → "950"; `< 10_000` → one decimal "8.4k"; `< 1_000_000` → "84k";
  else "1.2M" with one decimal, trailing ".0" dropped ("1M").
- `contextLine(_ usage) -> String?`: "42% · 84k / 200k"; nil without a context fraction.
- `detailLine(_ usage: CodingChatUsage?, turns: Int) -> String`: parts joined with " · ": "Cache hit N%" (when
  known), "N turn(s)", "$0.34" (cost with two decimals, when known). Board line 931.

Rejected: (a) computing the percent in the view: the rule is testable only in ConductorCore on Linux CI
(`AGENTS.md`: zero UIKit/SwiftUI in ConductorCore). (b) Treating `input_tokens` as the whole prompt: undercounts
the denominator and inflates the hit share.

### D5 [planner-decided, H3] Context ring pill and Context sheet

- Ring pill (board `.ctx-pill`, lines 220-227, 1055-1061): a `ToolbarItem(.topBarTrailing)` before the terminal
  button. Capsule, `Theme.card`, 1 pt `Theme.border`; a 15 pt ring (`Circle().stroke(Theme.border, 2.4)` under
  `Circle().trim(0, fraction).stroke(Theme.primary, 2.4, round cap)` rotated −90°) and the percent in monospaced
  `.caption2.weight(.semibold)`. Accessibility label "Context". Shown only when `usage?.contextPercent` is not nil;
  otherwise the toolbar shows only the terminal button. Note: the ring colour stays `Theme.primary` at every
  fill, as on the board.
- `App/Coding/CodingContextSheet.swift`, presented like D2 (`Theme.popover`, medium/large detents):
  - header "Context" + "Done";
  - card (`Theme.card`, 1 pt border): "Context Window" semibold and `contextLine` right-aligned in monospaced;
    an 8 pt capsule bar, track `Theme.accent`, fill `Theme.primary` at the fraction; `detailLine` in `.caption`
    `Theme.mutedForeground`. Without context numbers the card shows "No context reported yet" and the detail
    line;
  - field rows (board `.field-row`): Repository (repo name from `CodingChatsModel` repos is not available in the
    thread, so the last path component of `cwd`), Branch (`branch` or "—"), Workspace ("Isolated worktree" when
    `isolated`, else "Shared folder"), Harness ("Claude Code" / "Antigravity" / "Codex" / raw, the existing
    `harnessTitle` wording in `NewCodingChatSheet.swift`, moved to a shared `CodingHarness.displayName`
    extension in the app);
  - "Compact context" primary button, full width, 44 pt. Disabled while `!state.canCompact` or
    `state.isCompacting` (shows a `ProgressView`). On tap it calls `model.compact()` and dismisses the sheet when
    the call returns with no error.

Rejected: (a) putting the ring in the composer bar: the board puts it in the nav bar. (b) Looking up the repo's
`org/name` with a `repos()` request from the thread: one more request for a label; the `cwd` folder name is the
repo checkout name in every workspace hostd creates. Kept difference "conductor-ios" vs the board's
"Shadowsong27/conductor-ios" is written in `## UI evidence`.

### D6 [planner-decided, H3] Compact in the core

`CodingChatThreadCore` adds `public func compact() async` and `State.isCompacting: Bool`, and
`State.canCompact: Bool = chat open && sessionId != nil && !isSending && !isCompacting && !hasTurnRunning`
(the server refuses a compact while a turn runs; a chat without a stored session has nothing to compact).
- `client.compactCodingChat(chatId:) -> CodingTurnStarted` posts `POST /api/v1/coding-chats/{id}/compact`
  with no body.
- Success does what a started `send` does: bump `readGeneration`, `liveTurn = LiveTurn()`,
  `turnStartedAt = now()`, follow `started.streamPath` when active. The compact part arrives through the stream
  and the reload, already rendered (`CodingPart.compact`).
- 409 `turn_in_progress` → no error, `await load()` (copied from `send`'s conflict path,
  `CodingChatThreadCore.swift:255-258`). Any other error → `state.error`.
- App: `CodingChatThreadModel.compact()` forwards.

### D7 [planner-decided, H3] Send result: started or queued

- `Models/CodingChatModels.swift` adds `CodingQueuedMessage {id, text, createdAt}` (lenient; an entry without an
  `id` or `text` is dropped, Conductor Web's rule in `frontend/src/lib/message-queue.ts:13-23`), and
  `CodingChatView.queuedMessages: [CodingQueuedMessage]` (missing → `[]`).
- `CodingTurnSendResult` enum: `.started(CodingTurnStarted)` and
  `.queued(queued: CodingQueuedMessage?, queue: [CodingQueuedMessage])`, decoded from one body: `state ==
  "queued"` → `.queued`, else `.started`. `startCodingTurn` returns it.
- `stopCodingTurn` returns `[CodingQueuedMessage]` (the taken messages; `[]` on the existing 409
  `no_turn_in_progress` success path).
- `removeQueuedCodingMessage(chatId:messageId:)` sends `DELETE /api/v1/coding-chats/{id}/queue/{message_id}`
  through a new private `performNoContent(_:)` that runs `sendTransport` + `verifyStatus` and ignores the body,
  so a 204 is a success. `codingChatQueue(chatId:) -> [CodingQueuedMessage]` reads `GET .../queue`. Both ids are
  percent-encoded with the existing `percentEncodedSegment`.

Rejected: (a) branching on HTTP status: both answers are 202 (`status_code=202` on the route). (b) Sending the
DELETE through `perform` with an empty-JSON decode: `perform` rejects a non-JSON body.

### D8 [planner-decided, H3] Queue lifecycle in the thread core

- `State.queuedMessages: [CodingQueuedMessage]`, set from every `applyView`. `State.removingQueuedIds: Set<String>`.
- `canSend` becomes `chat open && !isSending && !(liveTurn?.isEnded ?? false)`. A running turn no longer blocks
  a send; a stream that ended and waits for its reload still does (kept so the pending-row baseline stays right,
  `testSendWaitsForReloadOfEndedTurn`).
- `send` reads `queuing = state.hasTurnRunning` first.
  - Queuing: no `pendingText` bubble; the request sends `mode: nil` (deprecated, and a mismatching mode is
    refused 409 while queuing); model and effort are sent as today.
  - Idle: unchanged (pending bubble, `mode` sent).
  - Answer `.queued(_, queue)` → `queuedMessages = queue`, `isSending = false`, composer stays cleared, the
    follow is untouched. Answer `.started` → today's path. A `.started` answer to a queuing send (the turn
    ended between the check and the send; the server flushes it as a new turn) takes the same started path.
  - Errors: unchanged; the text goes back to the composer.
- `removeQueued(id:)`: guard not already removing; insert into `removingQueuedIds`; DELETE; success → drop the
  message locally; 404 → re-read the queue with `codingChatQueue` (the message was already sent with a turn) and
  set `queuedMessages` to it, no error; other errors → `state.error`. Always remove the id from
  `removingQueuedIds`. Copied pattern: Conductor Web `removeOne`
  (`frontend/src/components/chat/use-server-message-queue.ts:136-158`).
- `stop()`: the taken messages go back into the composer as Conductor Web does: queued texts then the current
  composer text, empty parts dropped, joined with "\n" (`mergeQueuedIntoComposer`,
  `frontend/src/lib/message-queue.ts:30-32`); `queuedMessages = []`; then the existing reload.
- When the turn ends the server flushes the queue; the existing reload in `runFollow` clears `queuedMessages`
  (the view's queue is empty) and follows the flush turn.

Rejected: (a) a client-side queue sent when the turn ends: the server already owns the queue and it survives a
reload or an app restart. (b) Optimistic removal before the DELETE answers: a failed delete would make a message
reappear; the web client also removes on success.

### D9 [planner-decided, H3] Composer while streaming

`composerRow` (`CodingChatThreadView.swift:430`):
- Placeholder "Queue a follow-up…" while `hasTurnRunning`, else "Message". The field gets
  `.accessibilityIdentifier("coding-composer")` so the UI test finds it under either placeholder.
- While a turn runs: a Stop button, then the `ComposerSendButton`. Idle: only the send button. Stop is the
  existing `stop.circle.fill` symbol tinted `Theme.destructive`, drawn at 30 pt inside a 44 pt hit area, label
  "Stop". The board's stop (`.send-btn.stop`) is a white square on red; white is a literal colour, which
  `AGENTS.md` bans, and no theme token is a safe foreground on `destructive`. The symbol keeps the red stop
  look without a literal.
- `canTapSend` keeps its rule over the new `canSend`.
- Queued cards (`App/Coding/QueuedMessageCard.swift`, board `.queued-card`): rendered in the transcript after
  the `CodingStatusRow` (board order, lines 655-671), one per `queuedMessages` entry, 6 pt apart. Card:
  `Theme.card.opacity(0.75)` over the background, 1 pt dashed `Theme.border`, 12 pt corner. Leading "QUEUED" pill
  (monospaced `.caption2.weight(.semibold)`, `Theme.needsYou` text on `Theme.needsYou.opacity(0.14)` with a
  `Theme.needsYou.opacity(0.30)` border, 4 pt corner); text `.footnote` `Theme.mutedForeground`, up to 4 lines;
  trailing × (`xmark`, `Theme.mutedForeground`, 24 pt visual in a 44 pt hit area, accessibility label
  "Remove queued message"), disabled while its id is in `removingQueuedIds`. The cards also show when no turn
  runs (a queue left after a reload), so a stale queue can still be removed.
- `CodingScrollTrigger` gains `queuedCount`, so a new card scrolls into view at the bottom.

### D10 [planner-decided, H3] Fixtures and screenshots

- `UIFixtures.routes`:
  - `chat-1` view: `options` with a `claude` harness offering `claude-opus` (efforts low/medium/high/max) and
    `claude-sonnet` (low/medium/high); `usage` with `context_tokens: 84000`, `context_window: 200000`,
    `input_tokens: 2200`, `cache_read_tokens: 9000`, `cache_write_tokens: 340`, `cost_usd: 0.34`; `branch`
    `feat/ios-theme-parity`, `isolated: true`; `session_id` set.
  - `/api/v1/coding-chats/options`: the same catalogue, for the New Coding Chat sheet.
  - `/api/v1/coding-chats/chat-2/turns`: the queued body: `state: "queued"`, `queued_message` and
    `queued_messages` = one message "Also capture the Settings theme picker in both Light and Dark.", plus
    `turn_id`/`stream` of the fixture turn.
- `ScreenshotTests.captureScreens`, in the chat-1 thread after the Hide-keyboard check: tap "Model and effort",
  wait for "Model & Effort", capture `coding-model-sheet`, tap "Done"; tap "Context", wait for "Compact
  context", capture `coding-context-sheet`, tap "Done". The composer lookup switches to the
  `coding-composer` identifier. In the chat-2 thread after `coding-thread-live`: tap the composer, type
  "Also capture the Settings theme picker in both Light and Dark.", tap "Send", wait for the "QUEUED" text,
  capture `coding-thread-queued`.
- `ci.yml`: add the three screens to the per-theme list and raise the "of N" total by 6. `AGENTS.md`: raise the
  "N named PNG files" count by 6, on top of the count on current `main` (19 today, so 25). If HARN-4950 or any
  other change lands first, rebase and add 6 to the count that `main` then holds (for example 21 + 6 = 27). The edit applies to whichever job holds the screenshot step (HARN-4955
  may have moved it into a `ui-evidence` job).
- Render recipe: the CI `ios-simulator-screenshots` artifact is the repo's render recipe (`AGENTS.md`). This host
  is Linux; the coder relies on the PR's CI run for the PNGs.

### D12 [planner-decided, H3] Sequencing: build independently, reconcile on rebase

Re-plan answer (lead, 2026-12-29: "Correct only the sequencing in the plan"). The build does not wait for
HARN-4950 and declares no `add_blocked_by` on it, nor on HARN-4955 (unstarted). Model controls use the merged
options API and the existing New Chat view; nothing reads HARN-4950's output. Whichever change merges second
rebases on `main` and:
- keeps both flows in `NewCodingChatSheet.swift`: HARN-4950's New | Existing resume flow and this change's
  Model & Effort row (D2);
- moves any `loadOptions(chatId:)` call on `main` to `loadOptions(forceRefresh:)` (D1);
- keeps every screen in the CI list and `ScreenshotTests`, and sets the PNG count in `ci.yml` and `AGENTS.md`
  to the `main` count + 6, checking the upload/missing-PNG check counts the same total;
- applies the CI list edit to whichever job holds the screenshot step (HARN-4955 may rename it `ui-evidence`).
Rejected: (a) waiting on HARN-4950 (`add_blocked_by`): no real dependency; the lead removed the link.
(b) Splitting the New Chat row into a later ticket: drops a ticket requirement (H2).

### D11 No browser behaviour

Native SwiftUI only; the `modern-web-guidance` guides do not cover it.

## Visual Delta

Board: `docs/design/ios-ux-overhaul.html` (HTML board, no PNGs; inspected as HTML/CSS at the lines above).

- **Surface elevation.** Sheets on `--popover` (`Theme.popover`); cards and pills on `--card` (`Theme.card`) with
  `--border`; composer stays on `--sidebar` (`Theme.sidebar`); transcript on `--background`. The queued card is
  `card` mixed 75 % into `bg` → `Theme.card.opacity(0.75)` over `Theme.background`. Never flatten a card into
  its parent surface.
- **Primitives and heights.** Pills 30 pt visual (`.ctx-pill`, `.model-pill`) inside 44 pt hit areas (iOS HIG);
  Stop 30 pt, send 34 pt (existing `ComposerSendButton`); sheet cards 11-12 pt padding; segmented effort control
  is the native `Picker(.segmented)`. New shared primitives: `ModelEffortSheet` (thread + new chat).
- **Legacy visuals removed.** The two monospaced `Menu` labels with `chevron.up.chevron.down` in the composer bar;
  the two `Picker`s in the New Coding Chat sheet's "Model and effort" section; the composer's send/Stop swap.
- **Kept differences** (to write in `## UI evidence`): model card subtitle is the effort list, not a marketing
  description (D2); model titles are ids, not display names (D2); Repository row shows the folder name (D5); Stop
  is the `stop.circle.fill` symbol rather than a white square on red (D9).

Board region ownership: every element in the regions listed under Context is in this change. Other board
regions were owned by HARN-4953 (thread overhaul, merged) and HARN-4950 (Code tab, New | Existing).

## Reuse

Searched `git grep -n -E 'options|usage|queue|compact|Menu|Picker|stop' origin/main -- App Packages` and the
sibling checkouts for `queued_messages`, `cache hit`, `context_window`.

- `CodingChatOptions` / `CodingHarnessOption` / `CodingModelOption`: reused as-is for the `/options` answer.
- `CodingChatsCore.loadOptions`: refactored (no chat id, new client call).
- `ConductorAPIClient.codingChatOptions(chatId:)`: removed (replaced by `codingOptions()`).
- `CodingChatThreadCore.selectModel` / `selectEffort` / `defaultEffort`: reused unchanged by the sheet.
- `CodingChatDraft.selectModel` / `selectEffort`: reused unchanged by the new-chat row.
- `CodingChatThreadCore.send` / `stop` / `applyView` / `runFollow`: extended (queue result, taken messages,
  queued list); the follow and reload logic is reused for compact and the flush turn.
- `ComposerSendButton`, `ComposerTextField` (`App/Chat/ChatPrimitives.swift`): reused unchanged; the Conductor
  chat that shares them is not touched.
- `NewCodingChatSheet.harnessTitle`: refactored into a shared `CodingHarness.displayName` app extension, used by
  the sheet and the Context sheet.
- `lenientDecode` / `FailableDecodable` (`Models/LenientDecoding.swift`, `LossyArray.swift`): reused for usage and
  queued messages.
- Conductor Web `mergeQueuedIntoComposer`, `parseQueuedMessages`, `removeOne`: rules copied (D7, D8).
- Sibling views: no other iOS view has a model picker or bottom sheet of this kind; the Conductor chat
  (`App/Chat/ChatThreadView.swift`) has no model or queue UI. No duplicate primitive found.

## Risks / Trade-offs

- **R1** [HARN-4950 rewrites `NewCodingChatSheet.swift` and the screenshot list] → no wait; the change that
  merges second rebases and follows D12 (both flows kept, counts = `main` + 6).
- **R2** [A send while a turn ends races the server's flush] → the server answers `started` for a flush turn and
  the core follows it (D8); the web client handles the same race the same way.
- **R3** [`canSend` now true during a turn changes existing tests] → update
  `testSendIsIgnoredForClosedBlankOrRunningChat` and `testWakeReloadFailureKeepsRunningTurnAndBlocksSend` to the
  new rule; `testSendWaitsForReloadOfEndedTurn` must still pass unchanged.
- **R4** [UI typing in the Simulator is slow or flaky] → the queued screenshot waits on the fixture's answer text
  with `waitForExistence(timeout: 20)` like the other screens.

## Migration Plan

None. Client-only; every route is live on the server.

## Open Questions

None.
