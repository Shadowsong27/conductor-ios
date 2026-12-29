# Design: ios-epic-chat-core

This file is the design of the whole native Epic Chat. Decisions D1 to D12 are built in part 1 (this
change). "Part 2 design" at the end is the contract for the follow-on ticket.

## Context

App facts at `origin/main @ 27ad9a5`. Paths are below `Packages/ConductorCore/Sources/ConductorCore/`
unless they start with `App/`.

- `Networking/ConductorAPIClient.swift:502-528` (`makeRequest`) already sends the bearer token,
  `X-Actor-Kind: human` and `X-Actor-Id: ios-operator` on every request. Its helpers are `private`.
- `sendConductorMessage` (same file, line 162) posts with `sendUntilStream`: a 200 means the turn
  started, a 202 carries the queue. The app then reads the turn from another route.
- `codingTurnStream(path:)` (line 292) decodes NDJSON into `CodingTurnEvent`, but refuses any path
  outside `/api/v1/coding-chats/`.
- `Models/CodingChatModels.swift` has `CodingMessage` (parts and `createdAt`), `CodingQueuedMessage`,
  `CodingChatUsage` and `CodingChatOptions`. `Chat/CodingTurnStream.swift` has `LiveTurn`.
- `Models/ConductorChatModels.swift` has `ConductorSessionEntry`, with no `usage`. Its
  `ConductorMessage` drops the message time and the tool details, so it cannot anchor cards.
- `Models/TrackerModels.swift` `TrackerItem` has no epic mode. `DaemonStateSummary` has no Autopilot
  block.
- `Refresh/ForegroundPoller.swift` polls while a screen is visible and the app is active.

Server facts at `Shadowsong27/agentic-conductor origin/main @ 16c6f7b`:

| Route | Use |
|---|---|
| `GET /api/v1/conductor/epics/{id}/autopilot-chat` | `epic_id`, `agent_ready`, `session` (entry, `usage`, `messages`, `queued_messages`, or null), `turn_in_progress` |
| `POST` same path | Body `message`, optional `harness`, `model`, `effort`. 200 streams NDJSON; 202 has `queued_message` and `queued_messages` |
| `GET .../stream` | NDJSON of the running turn from its first line; 409 `no_turn_in_progress` |
| `POST .../stop` | `stopped`, `queued_messages`; 409 `no_turn_in_progress` |
| `POST .../new` | 201 with the same body as the first row; 409 `turn_in_progress` |
| `POST .../compact` | 200 streams NDJSON; 409 `nothing_to_compact` or `turn_in_progress` |
| `GET .../sessions` | Newest first; each entry has `title` |
| `GET .../actions?session_id=` | `session` (`id`, `turns`), `turn_in_progress`, `truncated`, `actions` (oldest first, at most 100) |
| `GET /api/v1/conductor/options?role=autopilot` | `harnesses`, `default_harness`, `default_model`, `default_effort` |
| `GET /api/v1/conductor/sessions/{id}` | A closed session's messages |
| `DELETE /api/v1/conductor/sessions/{id}/queue/{message_id}` | Removes one queued message |
| `PUT /api/tracker/v1/items/{id}/mode` | Body `mode`; 409 `north_star_brief_required` |
| `GET /api/tracker/v1/items/{id}/auto-drive-policy` | `epic_mode`, `revision`, `auto_drive_policy` |
| `GET /api/tracker/v1/items/{id}/decisions?limit=&offset=` | Newest first, `limit` at most 200 |
| `POST /api/tracker/v1/items/{id}/decisions/{decision_id}/override` | Body `decision`, `reopen` |
| `POST /api/v1/judgments/orders/promote` | Body `decision_id`, optional `text` (at most 500); 422 `text_required`, 409 `decision_promoted` |
| `GET /api/tracker/v1/projects/{id}/roadmap?include_closed=false` | Open epics with `epic_mode`, `decision_count`, `has_north_star_brief`, `features` |
| `GET /api/v1/state` | `autopilot`: `gate_mode` and `epics` (`id`, `key`, `project_key`, `title`, `running`, `decisions`), or null |

- The send route has no mode check (`src/conductor/chat/autopilot.py:880-905`). A chat therefore
  works in Autopilot, Standard and Paused mode, as the board says.
- The first send opens the session (`ensure_session`). There is no start call.
- The generic session routes refuse a message to an autopilot session (409 `autopilot_session`), so
  sends must use the epic route. The generic session read and the queue delete do accept it.
- The tracker writes need a human actor. The app already sends one.

## Goals / Non-Goals

**Goals**
- Give part 2 every state and action the board shows, tested without UIKit.
- Match Conductor Web's behaviour for sends, action cards, override and promote.

**Non-Goals**
- No SwiftUI screen, fixture or screenshot in part 1.
- No policy editing on the phone. The board stages a chat message instead.
- No Upward RSI list. The board does not show it.
- No backend change.

## Decisions

### D1 [planner-decided, H3] Two ordered parts: data layer, then screens

Estimated size: part 1 about 1,400 source and 900 test lines in 25 files; part 2 about 1,300 lines in
18 files. Part 1 can be reviewed from unit tests alone. Rejected: one pull request (above the
2,500-line guide); a split by screen (the Override button needs the sheet, so neither half is whole).

### D2 [planner-decided, H3] Reuse the coding-chat message, turn, queue and usage types

`EpicChatSnapshot` holds `agentReady`, `session: ConductorSessionEntry?`, `messages: [CodingMessage]`,
`queuedMessages: [CodingQueuedMessage]` and `turnInProgress`. `EpicChatSession` is the closed-session
read with the same message types. Both chats run on one server engine with one row and event shape.
`ConductorSessionEntry` gains `usage: CodingChatUsage?`, nil by default. `CodingChatOptions` gains
optional `defaultHarness`, `defaultModel` and `defaultEffort`.
Rejected: `ConductorMessage` (no time, so cards cannot be anchored); a third set of message types.

### D3 [planner-decided, H3] Client calls in an extension file; helpers become internal

New calls go in `Networking/ConductorAPIClient+EpicChat.swift`. The helpers it needs (`get`, `post`,
`postJSON`, `makeRequest`, `perform`, `performNoContent`, `sendTransport`, `verifyStatus`,
`encodeBody`, `percentEncodedSegment`) change from `private` to internal. They stay out of the public API.
The NDJSON reader inside `codingTurnStream` moves to an internal `turnEvents(path:)`.
`codingTurnStream` keeps its path guard and calls it. `epicTurnStream(epicId:)` builds its own path.
Rejected: growing the 893-line client file; a second NDJSON reader.

Send and compact use `sendUntilStream`, then the core follows `GET .../stream`. This is how
`sendConductorMessage` works. The server keeps the turn running when the first reader leaves.

### D4 [planner-decided, H3] `EpicChatCore` is a new state machine

`CodingChatThreadCore` is tied to a chat id, a stream path in the read, and Plan or Build mode. The
epic chat has none of these, and adds a mode, a poll and past sessions. `EpicChatCore` is separate and
reuses the value types and `CodingChatThreadCore.mergeQueuedIntoComposer`.
Rejected: a generic base for both cores. It would change a tested core for one new caller.

Rules:

1. **Activate** reads the chat, policy, sessions, options and actions. Only a failed chat read is a
   screen error. A failed action read keeps the last cards and sets `actionsError`.
2. **Send** works with no session and in every mode. It is blocked only on a past session, while
   another send is in flight, or on blank text. While a turn runs, the message is queued. A failed send
   puts the text back in an empty composer. `agentReady == false` shows a notice and does not block:
   the server's own refusal is the answer.
3. **Pick**: `harness`, `model` and `effort` are sent only after the operator changed one of them in
   this screen. This is the web rule (HARN-4874 D2). Changing the harness selects its first model.
4. **Follow** starts when a send or compact started a turn, or a read says a turn runs. When the stream
   ends, or answers 409 `no_turn_in_progress`, the core reads the chat again. If a turn still runs, it
   waits 2 seconds and follows again. Three failed reads in a row stop it with an error.
5. **Action poll** every 10 seconds through `ForegroundPoller`, doubled in Low Power Mode. A changed
   session id reads the sessions and the chat. A changed turn count or turn state reads the chat, so a
   turn that Autopilot started itself shows up. No reload replaces a turn that is being followed.
6. **Stop** merges the returned queue above the composer text. 409 `no_turn_in_progress` is a success.
7. **Past session**: `openSession(id)` reads a closed session and its own actions. It is read only.
   `openActive()` returns. A past session never reads as running.
8. **New chat** clears the thread and reads the sessions again. **Compact** needs an open session with
   turns and no running turn.
9. A generation number drops any answer that is older than the newest read, as in the other cores.

### D5 [planner-decided, H3] Mode switch: optimistic save, with a confirm when it starts work

`requestMode(_:)` returns nothing and sets state:

- The same mode does nothing.
- Autopilot with no North-Star Brief saves nothing and sets `needsBrief`. The screen opens the Policy tab.
- Leaving Paused sets `pendingMode`. The screen asks, and `confirmMode()` or `cancelMode()` follows.
- Every other change is saved at once.

A save shows the new mode first. A failure puts the old mode back and sets `modeError`. 409
`north_star_brief_required` puts the old mode back and sets `needsBrief`.

The web asks only when Proposed features wait. That count needs the full roadmap, and the Desk entry has
no roadmap. Leaving Paused is the one switch that can start builds, so the phone always asks. The board
does not draw this alert; it is a system alert, like "Start a new main chat?" in
`App/Conductor/ConductorChatsView.swift`. Rejected: saving with no question (one mis-tap starts builds).

### D6. Card words follow the web text

`EpicChatText.card(for:)` ports `cardWords` and `handoffSentence` from
`frontend/src/lib/autopilot-chat.ts:208-290`, which is the approved text of the same cards. An unknown
action kind is dropped at decode.

### D7. Card placement by turn

`EpicActionPlacement.place(messages:actions:)` ports `placeActions` from the same file. A turn starts at
a user message. An action belongs to the last turn that started at or before its time. It goes under
the last assistant message of that turn. The result is keyed by message index: `header`, `anchored`,
`footer`. An action before the first turn, or with no time, goes to `header`. An action whose turn has no
stored reply goes to `footer`.

### D8 [planner-decided, H3] `EpicBriefCore` owns policy and decisions

- Policy is read only: mode, `ui_design_board`, `release_closeout`, brief and guardrails.
- Decisions are read in pages of 200 until a short page. Row numbers are `total - index`, so the
  newest of five is `#D-5`, as on the board.
- `override(id:reason:)` sends `reopen: true`, which also opens the Desk question, as the web does.
  409 `decision_promoted` shows "Retire its standing rule first."
- `promote(id:text:)` first sends no text. 422 `text_required` sets `promoteTextFor`, and the next call
  sends 1 to 500 characters. 409 `decision_promoted` reads the list again.
- The action cards and the Decisions tab use the same two calls. After either succeeds, the screen asks
  `EpicChatCore` to read its actions again.

### D9 [planner-decided, H3] Epic rows come from each project's roadmap

One roadmap read gives the mode, the decision count, the brief flag and the features of every open
epic. `EpicChatsListCore` reads the native projects, then at most four roadmaps at a time. A failed
project keeps the others and sets one error line.

- `TrackerItem` gains optional `tracker` and `epicMode`. A project whose `tracker` is `plane` is skipped.
- `running` counts features with no outcome and status `running`, `in_progress` or `waiting_external`.
  `done` counts outcome `done`. `counted` counts outcome null, `done` or `failed`. These are the web
  Roadmap lane rules (`frontend/src/lib/roadmap-lane-build.ts:31-47, 385-437`). The web card chip has
  more states than the phone needs, so a feature with an open gate can count differently.
- Order: Autopilot, Standard, Paused; then more running first; then the key.
- The reply time comes from the epic's `sessions` route. It is read only when a row appears, and only
  for Autopilot and Standard. A failure leaves that part of the line out.

Rejected: the item list route (no counts); a chat read per epic at load (one request per epic).

Row text, from `EpicChatText.listLine`:

| Mode | Case | Text |
|---|---|---|
| Autopilot | running, or not all known | `2 running · 5 decisions · replied 2m ago` |
| Autopilot | 0 running | `0 running · 14/15 done · idle` |
| Standard | open session | `4 running · co-pilot chat open` |
| Standard | no open session | `4 running · no chat yet` |
| Paused | no brief | `draft brief in chat before starting` |
| Paused | has a brief | `paused · 3/7 done` |

In Runs, `EpicChatText.projectLine` gives `in_progress · 4 running`, or `planned · 14/15 features done`
when nothing runs.

### D10 [planner-decided, H3] The Desk strip uses the daemon state's Autopilot block

`DaemonStateSummary` gains `autopilot: AutopilotBlock?`. `DeskCore.loadAutopilot()` stores it apart from
`load()`. A failure or an empty list means no strip and no error, as on the web
(`frontend/src/components/desk/autopilot-strip.tsx`). The numbers are the first epic's, because the link
opens the first epic. The title names two epics, then `+N more`.

The Desk `running` counts runs, and the epic rows count features. The web has the same difference
between its Desk strip and its Roadmap.

### D11 [planner-decided, H3] `ProjectsCore.loadEpicOverviews` is a separate call

It fills `state.epicOverviews[projectID]` with the roadmap rows, keyed by epic id. `loadEpics` keeps its
request and its result. A failed overview read leaves rows with status only. It follows the same
credentials and generation checks as `loadEpics`.

### D12. Copy the approved board unchanged

`docs/design/ios-epic-chat.html` is copied from commit `175eb24e32f378dbd07bd0dfd40ed26c76f7e2f8`. It
holds no address or host name that the public-repo guard rejects (checked by search). `AGENTS.md` names
it in the approved boards line.

## UI approval

The board is approved and pushed: `docs/design/ios-epic-chat.html`, branch `docs/ios-epic-chat-board`,
commit `175eb24e`. It was rendered in light and dark for this plan (eight views each). Part 1 changes no
screen, so it has no render task and no `## UI evidence` section. Part 2 owns the render.

## Visual Delta (part 2)

- **(a) Surface elevation:** navigation bar, mode strip, composer and tab bar on `Theme.sidebar`. Thread
  and lists on `Theme.background`. Cards on `Theme.card`. The board draws both sheets on `--bg` with
  `--card` cards, so they use `Theme.background`, not `Theme.popover`.
- **(b) Shared primitives and heights:** the mode switch is `SegmentedSwitcher` at `compact`
  (28 pt track), the context pill 26 pt, card buttons 28 pt, sheet buttons 36 pt. Every tap area is
  44 pt. `StatusPill`-style capsules use `SourceBadge`.
- **(c) Legacy visuals replaced:** the flat Conductor list becomes three sections with uppercase
  headers. The project epic rows lose the status capsule for a mode pill, a second line and a chevron.
  The plain "open" text becomes a pill.

## Part 2 design

Board regions and where they go. All regions are part 2, except the board file itself.

| Board region | Part 2 work |
|---|---|
| Conductor tab | `Epic Chats` section with an `N open` count, then `Conductor Chats` and `Decision Chats` split by `ConductorChatRef.kind`. The first 8 epics show, then a `Show all N` row, so the other chats stay in reach |
| Desk strip | One card above the list: title, `2 running · 5 decisions · Gate: Act`, `Open chat →`. Primary-tinted border |
| Desk navigation bar | `N open` pill, warning colour above zero |
| Desk decision cards | Unchanged. The board draws them as context, and the ticket names only the strip |
| Runs, project epics | Header `Epics · tap to open Autopilot Chat`; open epics open the chat. Closed epics stay as they are and do not open |
| Navigation bar | Epic key in mono primary, then the title; Brief button with the decision count; `⋯` opens Sessions |
| Mode strip | `Paused`, `Standard`, `Autopilot`; active text is foreground, success or primary. The board says Standard where the web says Copilot; the board wins. Context pill opens Sessions |
| Thread | Primary-filled user bubble, key and time above each reply, Markdown and tool groups through `CodingMessageRow`, cards under their turn |
| Action card | Rule under the title, three-line clamp with `Show more`, footer `Logged in Decisions`, `Override`, `Promote`. A hand-off has a warning border and no footer. Promoted and overridden states as drawn |
| Live row and queue | `Autopilot is replying · 0:04`; queued card with `Remove` |
| Composer | `claude · sonnet · high ▾` opens the model sheet; placeholder `Message HARN-4897…`, or `Queue a follow-up for HARN-4897…`; Send, plus Stop while a turn runs. The board's "Simulate replying" button is a review aid and is not built |
| Past session | Warning banner `Past session #1 · closed · 22 turns` with `Open active`; the composer becomes `Open active session` |
| Brief & Log sheet | `Policy` and `Decisions (N)`; two value tiles, brief card, guardrails card, `Ask Autopilot to update brief`. With no brief, the button reads `Draft a brief with Autopilot` and stages the draft text |
| Decisions rows | `#D-5 · KEY question` with an `active` or `overridden` pill. A tap opens the row and shows `Override` and `Promote to Rule`. Override from a card opens this tab with that row open |
| Sessions sheet | One card per session (place in this epic, title, turns, time), `Compact chat`, `Start fresh chat` |

Part 2 view changes to shared files, each with a default that keeps today's look: a filled style on
`UserMessageBubble`, a text remove button on `QueuedMessageCard`, a label on `CodingStatusRow`, and an
optional harness row on `ModelEffortSheet`. `ContextRing` moves out of `CodingChatThreadView.swift` so
both screens use it.

Part 2 needs the `compact` size of `SegmentedSwitcher` from HARN-5000 (iOS 26 controls, open pull
request), so its ticket waits for HARN-5000 and for this change.

Part 2 screenshots, in `notion-light` and `catppuccin-frappe`: `epic-chat`, `epic-chat-live`,
`epic-chat-past`, `epic-brief-policy`, `epic-brief-decisions`, `epic-sessions` and `project-epics`, plus
updated `desk` and `conductor`. That is 14 more files on top of the count HARN-5000 leaves.

## Reuse

Search terms: `autopilot`, `epic`, `ConductorSessionEntry`, `LiveTurn`, `codingTurnStream`,
`mergeQueued`, `ForegroundPoller`, `AgeFormatter`, `SourceBadge`, `ContextRing`, `projectEpics`.
No epic chat code exists in the app.

| Symbol | Decision |
|---|---|
| `CodingMessage`, `CodingQueuedMessage`, `CodingChatUsage`, `CodingTurnEvent`, `LiveTurn` | Used as they are |
| `CodingChatThreadCore.mergeQueuedIntoComposer` | Used as it is |
| `CodingChatOptions`, `ConductorSessionEntry`, `TrackerItem`, `DaemonStateSummary` | Extended with optional fields |
| `ConductorAPIClient` | Extended; NDJSON reader extracted and shared |
| `DeskCore`, `ProjectsCore` | Extended with one separate read each |
| `ForegroundPoller`, `AgeFormatter`, `conductorErrorMessage`, `LossyArray` | Used as they are |
| `CodingChatThreadCore`, `ChatThreadCore` | Left as they are (D4) |
| `App/` primitives | Part 2 extends them, as listed above |

## Re-plan (2026-12-29)

The code is PR #17, head `592ee45efe205483385e5ca4b5417ca9f6b9739a` on
`feat/harn-5003-ios-epic-chat-core`. Line numbers below are at that head. `origin/main` is at `12e71ad`
and is already merged into the branch (`09533f6`). The epic owner asked for this re-plan (gate
`625af8df`, "Replan. Reuse PR #17 ... Plan only remaining core fixes"). D13 to D15 answer each reason.
The re-plan builds on the branch. It does not restart part 1.

### D13 [planner-decided, H3] A late send or compact success never follows while a past session shows

Defect: `send()` awaits `sendEpicMessage`. On `.started`
(`Chat/EpicChatCore.swift:275-292`) it sets `turnInProgress`, `liveTurn` and `turnStartedAt`, then
calls `startFollow()`. `compact()` does the same after `compactEpicChat` (`:366-373`). Both checked
`pastSession == nil` only before the await. So if `openSession(id:)` finishes while the request is in
flight, a late 200 marks the past session as running and opens `GET .../stream`. That breaks D4 rule 7
("A past session never reads as running").

Fix:

- `send()`, on `.started`: if `state.pastSession != nil` after the await, set `isSending = false` and
  return. Do not set `turnInProgress`, `liveTurn` or `turnStartedAt`, and do not call `startFollow()`.
  Keep `pendingText` and `pendingBaseline`. The message went to the active chat, so the active thread
  shows it until a read stores it.
- `compact()`, on success: if `state.pastSession != nil` after the await, return without changing turn
  state and without following. `isCompacting` is still cleared by the existing `defer`.
- Nothing else is needed for the active chat. `openActive()` calls `load()`.
  `applyLoadedSnapshot` (`:755-756`) already starts following when the read says a turn runs. So a turn
  that the late send or compact started is followed as soon as the operator returns.
- The other send paths need no change. The `.queued` branch and the `turn_in_progress` catch call
  `load()`, and `load()` already returns at once while a past session shows (`:209-212`). A failed send
  puts the text back in the composer, which is right: nothing was sent.

Rejected:

- Cancelling the send when a past session opens. The server may already have started the turn. The
  cancel path puts the text back in the composer, so a resend would post the message twice.
- Blocking `openSession` while a send or compact runs. The Sessions sheet can open at any time on the
  board, and the screen would need a new disabled state.
- Comparing a generation number instead of `pastSession`. `openActive()` before the 200 is the one case
  where following is right, and the `pastSession` check gets it right with no new counter.

### D14 [planner-decided, H3] A failed sessions read clears the reply time

Defect: `loadReplyTime(for:)` (`Chat/EpicChatsListCore.swift:192-214`) ignores any error (`:211`). A
row that had a reply time keeps it after a later read fails. "replied 2m ago" then shows a time this
read could not confirm. D9 says a failure leaves that part of the line out.

Fix: on a failure other than `CancellationError`, find the row again by id. If it still exists and is
not Paused, set its `repliedAt` to nil. Set no screen error: D9 keeps the error line for roadmap reads.
A cancelled read keeps the value, because it is not a failed read, only a screen that went away.

`hasOpenSession` is left as it is. It drives the Standard text ("co-pilot chat open"), not the reply
part, and the owner's answer names only `repliedAt`.

Rejected: a per-row error flag. No screen shows it, and nil already omits the part
(`EpicChatText.listLine`).

### D15. Why the CI jobs were cancelled, and the merge proof

Facts, read with `gh api repos/Shadowsong27/conductor-ios/actions/runs/<id>/jobs`:

| Run | Head | macos | ui-evidence |
|---|---|---|---|
| 52474698764 | 56b01c0 | success | success |
| 52477436401 | 2b9c8dd | cancelled, no runner | cancelled, no runner |
| 52480321452 | ba0527a | success (core tests ran) | cancelled, no runner |
| 52483854167, 52484842493 | bb17a15, c5e6dac | cancelled by the next push | cancelled by the next push |
| 52485911206 | 592ee45 | cancelled, no runner | cancelled, no runner |

- Every "cancelled, no runner" job has an empty `runner_name` and 0 steps. It was cancelled exactly
  15 minutes after it was queued, with no newer push. So no test ever ran or failed in those jobs. The
  code did not cause the cancels: they come from macOS runner capacity. In two of the cases, HARN-5010
  CI jobs on macOS ran at the same time (`52474206681`, 07:36 to 08:32).
- The two other cancels come from `concurrency: cancel-in-progress` in `.github/workflows/ci.yml`. A
  push while CI runs cancels the run on the earlier head.
- The ConductorCore tests did pass on macOS twice (56b01c0 and ba0527a). They have not run on the head
  after the later fixes.

Merge proof for the final head:

1. Push all fixes as one push. Do not push again while CI runs.
2. If a job ends cancelled with no runner (empty `runner_name`, 0 steps), re-run it with
   `gh run rerun <run-id> --failed`. Do not change the workflow: this ticket changes no `.github/` file.
3. The final head needs `macos` (its `Run ConductorCore tests` step), `ui-evidence`,
   `public-repo-hygiene` and a fresh `conductor-review` pass. Quote the macOS test summary line in the
   PR. If a job still gets no runner after two re-runs, the builder escalates it as a runner capacity
   issue, not a code issue.

### Re-plan reuse

No new symbol. D13 reuses the existing `pastSession` guard and the follow start in
`applyLoadedSnapshot`. D14 reuses the existing row lookup in `loadReplyTime`. Tests reuse
`ControlledTransport`, `activateControlled`, `EpicTestFixtures` and `ListTestFixtures`. Search terms:
`pastSession`, `startFollow`, `loadReplyTime`, `repliedAt`.


## Risks / Trade-offs

- **R1** [A new roadmap read per project is heavy on a phone] -> Four at a time, open epics only, read on
  appear and pull to refresh, never on a timer.
- **R2** [A stale read replaces a live turn] -> The generation rule (D4.9) and the follow rule (D4.5).
- **R3** [The server changes a wire field] -> Decoding is lenient. Only ids are required.
- **R4** [Two feature counts differ from the web in edge cases] -> D9 states the rule.
- **R5** [Eligible build hosts are Linux and may have no Swift toolchain] -> The `macos` CI job runs the unit tests on
  every pull request, and its result is the proof.
- **R6** [HARN-5010 edits the transport and other shared files] -> No shared contract. A text conflict is
  resolved at merge.
- **R7** [macOS runners stay busy and jobs are cancelled after 15 minutes in the queue] -> D15: re-run the
  failed jobs, and push once.
- **R8** [The send test depends on the order of held responses] -> `ControlledTransport` answers each
  request by index, so the test fixes the order: the past session opens first, then the 200 arrives.

## Open Questions

None.
