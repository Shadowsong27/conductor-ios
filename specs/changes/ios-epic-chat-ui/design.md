# Design: ios-epic-chat-ui

Part 2 of 2. The contract is `specs/changes/ios-epic-chat-core/design.md`, sections "Visual Delta (part 2)"
and "Part 2 design". This file adds what is needed to build it, and corrects it in D4 and D5.

## Context

Facts at `origin/main @ 53ee6bf`. HARN-5003 (PR #17) and HARN-5000 (PR #15) are merged.

- `EpicChatCore`, `EpicBriefCore`, `EpicChatsListCore`, `EpicChatText` and `EpicActionPlacement` are in
  `Packages/ConductorCore/Sources/ConductorCore/Chat/`. `DeskCore.loadAutopilot()` and
  `ProjectsCore.loadEpicOverviews(projectID:)` exist. No file in `App/` calls any of them.
- `AutopilotBlock.stripTitle` and `stripMeta` already hold the Desk strip text
  (`Models/DaemonStateSummary.swift:171-190`).
- `SegmentedSwitcher` has the `compact` size (`App/SegmentedSwitcher.swift:7-29`). It has no per-option colour.
- `ContextRing` and `ModelPill` are private in `App/Coding/CodingChatThreadView.swift`.
- `ci.yml:255` names 15 screens for 2 themes. With the Nord file that is 31 (`ci.yml:268`, `AGENTS.md:16`).
- `FixtureTransport` (`App/UIFixtures.swift`) answers by path only. It ignores the method and the query.

Server facts at `Shadowsong27/agentic-conductor origin/main @ df3c96401`:

- `conductor_chat_ref` (`src/conductor/persistence/role_messages.py:952-977`) gives the kinds `main`,
  `project`, `decision` and `later`. Epic sessions are not in this list, so no chat shows twice.
- A pick of a harness with `chat_ready: false` is refused (`src/conductor/server/chat.py:276`).

## Goals / Non-Goals

**Goals**
- Every region of the board, in light and dark, driven by the part 1 cores.
- Coding Chat, Desk, Conductor and Runs keep their behaviour outside the regions named here.

**Non-Goals**
- No policy editing on the phone. No Upward RSI list. No backend change.
- No change to the Desk decision cards. The board draws them as context (part 1 design).
- The board's "Simulate replying" button is a review aid. It is not built.

## UI approval

The board is approved: `docs/design/ios-epic-chat.html` on `main`, copied from
`docs/ios-epic-chat-board` commit `175eb24e`. For this plan it was rendered in `notion-light` and
`catppuccin-frappe`: chat, live, past, conductor, desk, projects, policy, decisions, sessions. The render
recipe for the app is the `ui-evidence` CI job.

## Visual Delta

- **(a) Surface elevation.** `Theme.sidebar`: navigation bar, mode strip, composer, tab bar.
  `Theme.background`: thread, lists and both sheets. `Theme.card`: cards, value tiles, context pill, model
  button, text field. The epic sheets do not use `Theme.popover`; the model sheet keeps it, as today.
- **(b) Primitives and heights.** `SegmentedSwitcher` compact (28 pt track) for the mode and for the sheet
  tabs. Context pill 26 pt. Card buttons 28 pt. Sheet buttons and `Open active session` 36 pt. Send and Stop
  34 pt circles. Every tap area is 44 pt. Radius: cards 8 (`panelCornerRadius`), buttons 6
  (`controlCornerRadius`), user bubble 14/14/4/14, composer field 18.
- **(c) Legacy visuals replaced.** Conductor: one flat list becomes three sections, and the plain `open`
  text becomes a pill. Project epics: the status capsule goes, and a mode pill, a second line and a chevron
  replace it. Coding Chat keeps every visual.

| Board region | File |
|---|---|
| Conductor tab, three sections | `App/Conductor/ConductorChatsView.swift`, `App/Epic/EpicChatsModel.swift` |
| Desk strip and `N open` pill | `App/Desk/DeskListView.swift`, `App/Desk/DeskModel.swift` |
| Project epic rows | `App/Runs/ProjectDetailView.swift`, `App/Runs/RunsModels.swift` |
| Navigation bar, mode strip, past banner, thread, live row, queue | `App/Epic/EpicChatView.swift` |
| Composer, model button, locked composer | `App/Epic/EpicComposer.swift` |
| Action card | `App/Epic/EpicActionCard.swift` |
| Brief & Log sheet | `App/Epic/EpicBriefSheet.swift` |
| Sessions sheet | `App/Epic/EpicSessionsSheet.swift` |

## Decisions

### D1 [planner-decided, H3] One pull request, 30 files

New: 7 files in `App/Epic/`. Changed: 13 in `App/`, `UITests/ScreenshotTests.swift`, `ci.yml`,
`AGENTS.md`, 4 core files, 3 core test files. That is 30, or about 1,800 lines, below both split limits.
Rejected: a split by entry point. A row that opens nothing cannot be reviewed.

### D2 [planner-decided, H3] One view model per epic screen owns both cores

`EpicChatModel` (`@MainActor`, `ObservableObject`) follows `CodingChatThreadModel`. It owns one
`EpicChatCore`, one `EpicBriefCore` and the poller from `makeActionPoller`. It publishes `chat` and `brief`.

- `EpicChatRoute` (`id`, `key`, `title`, `mode`; `Identifiable`, `Hashable`) is the one navigation value.
  All three entry points push `EpicChatView(route:credentials:transport:)` with
  `navigationDestination(item:)`, as `ConductorChatsView` does today.
- `activate()` activates the chat core, loads the decisions for the Brief count, then starts the poller.
- Leaving the screen or the foreground stops the poller and calls `deactivate()`. Coming back calls
  `wake()` and `loadPolicy()` (D3). A sheet over the screen does not stop it.
- `brief.onActionsChanged` calls `chat.refreshActions()`. When the ids of `chat.actions` change, the model
  reads the decisions again, so the count and the log keep up. Compare ids only, or an override loops.
- Low Power Mode is passed to the poller as in `RunsListView`.

Rejected: a model per sheet. A card and the Decisions tab must share promoted and overridden state.

### D3 [planner-decided, H3] The policy can be read again, and an old read never wins

Gap: `EpicChatCore` reads the policy only in `activate()`. The board's own flow is: no brief, stage "Draft a
North-Star Brief", Autopilot writes it, then switch to Autopilot. The core would still hold "no brief" and
refuse the switch until the operator leaves the screen.

Fix: `loadPolicy()` becomes public, with a sequence number. Each read and each mode save takes the next
number, and a read whose number is old changes nothing. The model calls it on `wake()`, when the Brief sheet
opens, and before `requestMode(.autopilot)` when the policy has no brief.
Rejected: a read inside `requestMode`. It changes a tested call for every caller.

The mode strip shows `route.mode` and is disabled until the first policy arrives, and while a mode request
runs. Before that the core says Paused, which would be wrong for a running epic. When the policy read
failed, the next `wake()` or opening the Brief sheet reads again.

### D4 [planner-decided, H3] The project row shows the epic's own status

The board has `in_progress · 10/10 features done` and `planned · 14/15 features done`.
`EpicChatText.projectLine` writes `planned` whenever nothing runs, so it cannot make the first row.
It gains `status:`: `<status> · N running` when something runs, else `<status> · D/C features done`. An empty
status leaves that part out. No app code calls it yet, so only its test changes.

### D5 [planner-decided, H3] Decision rows: key and decision first, rationale below

Part 1 wrote `#D-5 · KEY question`. The board shows `#D-5 · HARN-4948 Finish as is` over
`PR #2287 100% green...`: that is the decision, then the rationale. The board wins. Add
`EpicChatText.decisionRow(_:)`, which returns `CardText`:

- Title: `#D-<n> · <KEY> <first line of the decision>`. The key comes from a question of the form
  `[KEY-1] category: question`, the web rule (`frontend/src/lib/epic-brief.ts:262`). No key: leave it out.
- Summary: the rationale, or the question when the rationale is empty.

An open row also shows the question without its prefix, and the full decision.

### D6 [planner-decided, H3] A list reload keeps the known reply state

`EpicChatsListCore.load()` builds new rows, so `repliedAt` and `hasOpenSession` are lost on each return to
the tab. A Standard row then says `no chat yet` for a moment, although its chat is open. `load()` copies both
values from the old row with the same id, except when the new mode is Paused. The next reply read corrects
them, and a failed one still clears `repliedAt` (part 1, D14).

The model counts completed loads. Each visible row reads its reply time in `.task(id: loadCount)`, so a
reload also refreshes rows that stay on screen.

### D7 [planner-decided, H3] Leaving Paused asks with a system alert

Title: `Start HARN-4897 in Autopilot?` (or `Standard`). Text: `Waiting features can go to triage and start
work.` Buttons: `Start` and `Cancel`. The wording follows the web (`auto-start-confirm.tsx`).

Trap: SwiftUI sets `isPresented` to false before the button's task runs. If that setter calls `cancelMode()`,
`confirmMode()` finds nothing to confirm. So the alert uses its own `@State` flag. It is set when
`requestMode` returns with `pendingMode` set. Only the `Cancel` button calls `cancelMode()`.

After `requestMode` or `confirmMode` returns with `needsBrief`, the screen opens the Brief sheet on Policy.
Check the state after the call, not with `onChange`: a second tap does not change the flag.
`modeError` shows under the strip as `Epic mode not saved. <text>`.

### D8 [planner-decided, H3] One sheet slot, and drafts go to the active chat

`.sheet(item:)` with one enum: `brief(tab, decisionId, action)`, `sessions`, `model`. Several `.sheet`
modifiers on one view can drop one of them.

- `Ask Autopilot to update brief` closes the sheet, stages `briefChangeText`, and focuses the composer in the
  sheet's `onDismiss` (focus set while a sheet is up is lost). With
  no brief the button reads `Draft a brief with Autopilot` and stages `briefDraftText`. On a past session
  it calls `openActive()` first, because the past composer is locked.
- Sessions: a tap on the open session calls `openActive()`; a tap on a closed one calls `openSession`. The
  sheet closes. `Compact chat` is disabled unless `canCompact`. `Start fresh chat` is disabled while a turn
  runs; on a past session it calls `openActive()` first, because `startNewChat()` ignores a past session.
  Both close the sheet at once, as on the board. An error shows above the composer.
- The session number is its place in this epic: oldest is 1. The list is newest first, so it is
  `count - index`. `ConductorSessionEntry.number` counts across epics and is not used.
- Card meta: open is `14 turns · active 2m ago`, closed is `22 turns · Dec 28`. No title: `Session #2` only.

### D9 [planner-decided, H3] Override and Promote

- A card's `Override` opens Decisions, scrolls to that row, opens it and shows the reason field. A tap on a
  row opens it with `Override` and `Promote to Rule`.
- The reason form has a text field, the line `Work already started is not undone.`, `Cancel` and
  `Confirm Override`. The confirm is disabled for blank text and while `overridingIds` holds the id. Text
  is cut at 4,000 characters, the web limit.
- `Promote` runs in place. When `promoteTextFor` is this id after the call, the Decisions row opens with a
  rule text field (500 characters) and `Promote with this text`. The model tracks ids being promoted, so a
  second tap sends nothing.
- A decision is promoted when it has `promotedRuleId` or its id is in `promotedIds`. The footer then reads
  `Promoted to CoS Rule` and drops `Promote`. An overridden card shows `Overridden: <text>` and no buttons.
- An action with no decision has no footer.
- `EpicBriefCore` keeps `actionError` until the next action. Add `clearActionError()`, called when the sheet
  closes and after a send. The error shows in the sheet when it is open, else above the composer.

### D10 [planner-decided, H3] Thread rules

- Stored replies use `CodingMessageRow` under a header line: key in mono primary, then `2m ago`. The live
  reply has the key with no time.
- `EpicActionPlacement.place` gives header, anchored and footer cards. Header cards come first in the
  thread. Footer cards come after the last stored message and before the live reply.
- A past session shows its own messages and cards, and no pending text, queue or live row.
- `Show more` appears only when the text is cut at three lines. Measure it: compare the height of the
  three-line text with the height of the full text in a hidden background. Do not guess from the length.
- Relative times come from `AgeFormatter` inside a 30-second `TimelineView`.
- Notices use the web text. Not ready: `The Autopilot agent is not set up on this daemon, so it cannot
  answer.` Cut list: `Showing the newest 100 actions. Brief & Log has every decision.` Failed action read:
  `Actions not read. <text>`. Empty chat: `Tell Autopilot what to do, or ask what it did.`
- Scrolling follows the coding thread: start at the bottom, follow new content only when at the bottom, and
  jump there on send. The scroll view has the past session id, or `active`, as its identity, so a session
  switch starts at the bottom. The two threads keep separate scroll code. Rejected: a shared container now;
  it would rework the coding thread that HARN-5010 has just tuned for memory.

### D11 [planner-decided, H3] Composer

The model button reads `claude · sonnet · high ▾` in mono. It opens `ModelEffortSheet` with a harness row
that lists only harnesses with `chatReady`. The button is disabled with no options. The placeholder is
`Message <KEY>…`, or `Queue a follow-up for <KEY>…` while a turn runs. The Stop button shows only then.
`Hide keyboard` shows while the field has focus, as in Coding Chat. On a past session the composer is one
`Open active session` button. With no key, the title is used.

### D12 [planner-decided, H3] Entry points

- **Conductor:** `Epic Chats` with `N open`, then `Conductor Chats` (`main`, `project`, and any other kind),
  then `Decision Chats` (`decision`). An empty section is not shown. The first 8 epics show, then
  `Show all N`. A failed epic read shows its error in that section, and the chats below still work. The
  existing empty state stays for no chats. Dot and key colour: primary, success, muted by mode.
- **Desk:** the strip loads beside the decisions and stays when there are none. It opens the first epic in
  the block. The pill counts `state.decisions` and shows after the first load.
- **Runs:** an open epic of a native project opens the chat. A project whose `tracker` is `plane` keeps
  the old header and is not tappable: the epic routes do not serve it. With no overview the row shows the
  status alone and the mode from the item, if it has one. Closed epics stay as they are.

### D13 [planner-decided, H3] Shared view extensions, each with a default that keeps today's look

| View | Extension |
|---|---|
| `SegmentedSwitcher` | `activeColor: ((Option) -> Color)? = nil` for the selected text |
| `UserMessageBubble` | `style: .tinted` (default) or `.filled`: primary fill, `primaryForeground` text |
| `ComposerTextField` | `cornerRadius: CGFloat = 14` |
| `QueuedMessageCard` | `removeStyle: .icon` (default) or `.text`: label above the text, `Remove` button |
| `CodingStatusRow` | `label: String? = nil`: one plain line `<label> · 0:04`, no card |
| `ModelEffortSheet` | `harnesses`, `selectedHarness`, `onSelectHarness`, empty by default |
| `SourceBadge` | styles `.success` and `.warning`, with the colours of `.tmux` and `.live` |
| `ContextRing` | moved to `App/Chat/ChatPrimitives.swift`, `size` 15 by default, 12 here |

New shared pieces in `App/Chips.swift`: `SectionHeaderLabel` (11 pt, uppercase, optional trailing count) and
`CompactButton` (28 or 36 pt, plain or primary), used by the lists, cards and sheets.

### D14 [planner-decided, H3] Fixtures and screenshots

Two epics, because fixtures answer by path only. `epic-1` is idle: a finished turn, an answer card, a settled
hand-off card, one open and one closed session. `epic-2` has a running turn, one queued message and a stream
that never ends, like `chat-2`. No test sends a message or saves a mode. Message times are set so both cards
fall in the last turn (user message 125 minutes ago, cards at 120 and 12, reply at 2).

New screens: `epic-chat`, `epic-chat-live`, `epic-chat-past`, `epic-brief-policy`, `epic-brief-decisions`,
`epic-sessions`, `project-epics`. In two themes that is 14 files, so 45 in all. `desk` and `conductor` keep
their names and show the new content. The epic screens run in two new test functions, one per theme, so the
existing flow stays readable. Together they open the chat from all three entry points.

### Kept differences from the board

- iOS draws the navigation title in the centre and its own back chevron. `.toolbarRole(.editor)` removes the
  back text to leave room for the title. If it moves the title, that also matches the board.
- Icons are SF Symbols (`book`, `ellipsis`), not emoji.
- Mode segments have equal widths, in a control of at most 240 pt.
- Pill backgrounds mix with card, not with the page: the shared `SourceBadge` look.
- The board shows a queued card on the past view. That is left-over demo state.

## Reuse

Search terms: `Epic`, `Autopilot`, `ContextRing`, `ModelPill`, `SourceBadge`, `PulseDot`, `sectionHeader`,
`relativeAge`, `navigationDestination(item`, `ForegroundPoller`. `App/` has no epic screen.

| Symbol | Decision |
|---|---|
| Part 1 cores and models | Used. Four extensions: D3, D4 and D5, D6, `clearActionError` (D9) |
| `CodingMessageRow`, `ComposerSendButton`, `InlineErrorLine`, `PulseDot`, `AgeFormatter` | Used as they are |
| Views in the D13 table | Extended with defaults |
| `ModelPill` in the coding thread | Left. The board draws a different button here |
| `CodingContextSheet` | Left. It shows repository and branch, which an epic does not have |
| `ChatThreadView`, `CodingChatThreadView` | Left, apart from moving `ContextRing` out |
| `relativeAge` in `DeskListView` | Left. Not in scope |

Coordination: HARN-5022 (race tests for `EpicChatCore`) is active. It adds tests only, in
`EpicChatCoreTests.swift`. This change adds one test there and does not alter the paths it covers
(`startNewChat`, `pollActions`, `runFollow`). A text conflict is possible; a dependency is not.

## Tests

No integration test is needed. The core changes get unit tests. The screens are proved by the `ui-evidence`
job, whose steps fail when a named element is missing. Build hosts are Linux and may have no Swift
toolchain, so the `macos` and `ui-evidence` CI jobs are the proof.

## Risks / Trade-offs

- **R1** A compile error shows only in CI -> run the job on a first push, then fix in one push. A push
  cancels the running job.
- **R2** macOS jobs can be cancelled after 15 minutes with no runner -> re-run with
  `gh run rerun <run-id> --failed`. After two such re-runs, report a runner capacity problem.
- **R3** `ui-evidence` has a 40-minute limit and gets two more app launches -> read the job time in the
  pull request. Do not raise the limit without saying so.
- **R4** `.equatable()` on `CodingMessageRow` hides changes in new inputs -> the header and cards sit
  outside that row, so its inputs do not change.
- **R5** Each open epic row makes one sessions read -> only visible rows read, and at most 8 show first.

## Open Questions

None.
