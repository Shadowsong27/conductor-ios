## Context

Facts are read at `conductor-ios origin/main @ 3747fae` and `agentic-conductor origin/main @
0be1c8d79`. This change starts from D9 of `specs/changes/coding-chat-ios-core/design.md`.
Core paths below are relative to `Packages/ConductorCore/Sources/ConductorCore/`.

**App today.**
- `RootTabView` has four tabs and no selection binding (`App/RootTabView.swift:8-68`). Each tab
  is a `NavigationStack` with `ServerGate` and a settings button.
- `AppSession` owns long-lived models and tells them when credentials change
  (`App/AppSession.swift`, `runsModel`).
- `ChatThreadView` holds its user bubble (twice), composer field and send button as private code.
- The `App/` target has no tests. Rules that need a test go in `ConductorCore`.

**Server facts the screens depend on** (`src/conductor/server/coding_chats.py`,
`src/conductor/chat/coding.py`, `src/conductor/hostd/terminals.py`).
- Harness options come only inside `GET /coding-chats/{id}`. With no chat, there is no source
  of model names. A create without model and effort takes the harness's first offered model.
- `repo_id` and `cwd` exclude each other. `worktree=true` needs `repo_id`. A repo with no
  `worktree` key gets a worktree.
- Build needs an isolated workspace, else 422 `build_requires_isolation`. A repo worktree and a
  "home" chat (no repo, no cwd) are isolated. A plain repo checkout is not. An existing folder
  is isolated only when it is a linked worktree in the canonical `.worktrees`.
- `label` is 1 to 80 characters. An open chat on the same folder gives 409 `cwd_in_use`.
- Create runs a `git fetch` and `git worktree add`, so it can take more than 15 s.
- Closing a running chat gives 409 `turn_in_progress`. Closing keeps the worktree.
- Stored rows, the user's included, are written when the turn ends (`end_turn`). During a turn,
  `messages` does not hold the message just sent.
- `last_turn_at` is stamped when a turn ends.
- The repo list is `GET /api/tracker/v1/repos`: rows with `id`, `org`, `name`
  (`src/conductor_tracker/api.py:786`, `contracts.py:1274`).

**Core facts to respect.**
- A live tool that has not finished has `isError == true` and `isFinished == false`
  (`Chat/CodingTurnStream.swift`, `.tool` case). A view must test `isFinished` first.
- `CodingChatsCore.State` gives only `unseenCount`, not which chats are unseen.
- `applyView` clears `pendingText` on any load after the send returns
  (`Chat/CodingChatThreadCore.swift`).

## Re-plan of 2026-12-26

Phases 1 to 3 and task 4.1 are built in open PR #7 (`feat/harn-4739-coding-chat-ui @ f9445bc`).
CI is green there. `conductor-review` is red with two Medium findings, and the coder round cap
is used up. The gate answer was: replan, keep the branch and the PR, repair both findings.
`origin/main` is still `3747fae`. D1 to D12 stand.

| Reason in the `replan-verdict:` note | Answer |
|---|---|
| (1) A failed wake after `deactivate()` drops the running turn | D13, task 5.1 |
| (2) The collapsed tool name is not capped at 180 pt | D14, task 5.2 |
| Tasks 4.2 and 4.3 are open | They run after phase 5, on the new head |

The repair starts from the head of `feat/harn-4739-coding-chat-ui`, not from `main`. There is no
second PR.

## Goals / Non-Goals

**Goals:**
- Every item in the ticket: tab, absent state, list, create, thread, tool cards, per-turn
  controls, dictation, badge and Terminal hand-off.

**Non-Goals:**
- Any server change. Lock-screen push is the server's `coding_chat_turn` webhook.
- Any change in the look or behaviour of Terminals and the Conductor chat.
- Image attachments, renaming a chat, reopening a closed chat, new app test targets.

## Decisions

### D1 [planner-decided, H3] One long-lived list model on `AppSession`, polled for the badge
The badge must update while another tab shows, so the list model cannot live in the Code view.

- New `App/Coding/CodingChatsModel.swift`, owned by `AppSession` like `runsModel`.
  `configure(credentials:)` builds a new `CodingChatsCore` (`UserDefaults.standard` as its
  `PreferenceStore`), or clears state when credentials are nil.
- It owns a `ForegroundPoller` with `session.refreshInterval` and Low Power Mode, as
  `RunsListView.ensurePoller` does. "Visible" means `capabilities.codingChats == true`.
  "Active" means `scenePhase == .active`, set from `RootTabView`. So a server without the
  capability gets no coding-chat request.
- `AppSession.apply` calls `configure` when credentials change and passes the capability.
- `AppSession` publishes `codingUnseenCount`, fed by the model. A nested `ObservableObject`
  does not refresh `RootTabView` by itself.
- The list view also loads on appear and on pull to refresh.

Rejected: a model inside the Code view (the badge stops when the tab is not loaded), and a
second poll timer beside `ForegroundPoller`.

### D2 [planner-decided, H3] Seen marks come from the open thread
- `CodingChatsCore.State` stores `unseenIDs: Set<String>`. `unseenCount` becomes computed.
- `markSeen(id:lastTurnAt:)` stores the given time when it is later than the current mark, then
  recomputes. It replaces `markSeen(id:)`; its tests move to the new call.
- The thread view calls it whenever `chat.lastTurnAt` changes in the thread's state. The thread
  reloads when a turn ends, so a reply read on screen never shows as unseen at the next poll.
- When the operator leaves the thread or the tab, the thread deactivates. A turn that ends then
  counts as unseen until the thread loads again.

Rejected: reloading the list on leaving the thread and marking from it. It costs a request, and
a slow answer leaves a false badge.

### D3 [planner-decided, H3] New-chat rules in a core value type
New `Chat/CodingChatDraft.swift`. It holds the sheet's fields and is pure.

- `workspace`: `repository(id: String?)`, `newFolder`, `folder(path)`. Default: `repository`.
- `worktree`, default `true`. Used only with a repository, and always sent with one, because the
  server treats a missing key as `true`.
- `buildAvailable`: false only for a repository without a worktree. For an existing folder it is
  true, because only the server can check it. Its refusal shows in the sheet.
- `mode` default `build`. Choosing an existing folder sets it to `plan`, because the server
  refuses Build in most folders. The operator can still pick Build there. The request sends `plan` when `buildAvailable` is false.
- `selectHarness` clears model and effort. `selectModel` applies the thread core's
  effort default. `defaultEffort` becomes internal so both use one rule.
- `request: CodingChatCreate?` is nil when the repository is not chosen or the path is blank.
  It trims the label, cuts it to 80 characters, and sends an empty label, model or effort as nil.
  Effort is never sent without a model.

Rejected: these rules in the SwiftUI sheet, where nothing can test them.

### D4 [planner-decided, H3] Options and repositories for the sheet
- Model and effort options: `loadOptions(chatId:)` on the first listed chat. With no chat, or on
  failure, the sheet hides both pickers and says "The server picks the model. You can change it
  in the chat."
- Repositories: new `ConductorAPIClient.repos()` for `GET /api/tracker/v1/repos`, decoded through
  `LossyArray<RepoRef>` (`id`, `org`, `name`) as `projects()` is.
  `CodingChatsCore.loadRepos()` fills `state.repos`, sorted by name, or `state.reposError`.
  A failure leaves the two folder choices usable.
- Create uses a 60 s request timeout. When create fails in transport, the core reloads the list
  and keeps the error, because the server may have made the chat.

Rejected: a hard-coded model list (it goes stale), and a new options route (second repository).

### D5 [planner-decided, H3] Keep the sent message visible through a wake
In `CodingChatThreadCore.applyView`, `pendingText` is cleared when the message is stored, or when
no send is in flight **and** the view has no active turn. Today a wake during a turn clears it,
and the operator's message vanishes until the turn ends. iOS sends `.inactive` for a
notification pull or a permission prompt, so this is common.

### D6 [planner-decided, H3] Dictation: on-device only, text merge in core
New `App/Coding/SpeechDictation.swift`, a `@MainActor ObservableObject` over `AVAudioEngine` and
`SFSpeechRecognizer`.

- Permission is asked on the first mic tap. `requiresOnDeviceRecognition = true`. When
  permission is refused or `supportsOnDeviceRecognition` is false, one inline line says why and
  the keyboard mic still works. Audio never goes to Apple's servers.
- Text merging is `Chat/DictationText.swift`: `init(base:)`, `update(transcript:endsSegment:)`,
  `text`. On-device results can restart from empty after a pause, so an ended segment (a result
  with `speechRecognitionMetadata`) is kept. A later transcript that begins with the kept
  segment replaces it. Any other transcript is added after a space.
- The field is read-only while dictating. The mic button becomes a stop button.
- It stops on a second tap, on send, on leaving the screen and on `.background`. It does not
  stop on `.inactive`, because the permission prompt causes that.
- Stopping removes the tap, ends the request and deactivates the audio session with
  `.notifyOthersOnDeactivation`.
- **Threading rule.** The tap block and the Speech callbacks run off the main thread. Create
  them in `nonisolated static` functions and hop back with `Task { @MainActor in }`. A block
  written inside a `@MainActor` method inherits that isolation and can trap at run time.
- `project.yml` gets `NSSpeechRecognitionUsageDescription` and `NSMicrophoneUsageDescription`.

### D7 [planner-decided, H3] Terminal hand-off
- Toolbar button "Open in Terminal" (`terminal` icon). Enabled when the chat has a `sessionId`,
  is not closed, no turn runs and no open is in flight.
- On `openedTerminal`, the view pushes `TerminalScreen` with
  `TerminalRoute(target: .conductor(id: record.id), title: record.label ?? record.tmuxSession,
  initialMode: .fit, isConductor: true)`, as `SessionInboxView.open(record:)` does. It then
  calls `clearOpenedTerminal()`.
- Coming back runs the thread's `.task` again, so it reloads.

### D8 [planner-decided, H3] Shared chat primitives (per agent-practices DR3)
New `App/Chat/ChatPrimitives.swift` with `UserMessageBubble(text:isPending:)`,
`ComposerTextField` and `ComposerSendButton`. `ChatThreadView` and the new thread both use them.
The code moves as it is, so the Conductor chat looks and behaves the same.

Rejected: one generic thread view for both chats. Their states and rows differ too much. A copy
of the bubble would be the third one.

### D9 [planner-decided, board waived] Code tab states
`App/Coding/CodingTabView.swift`, inside the usual `NavigationStack` and `ServerGate`. The tab
label is "Code" with `chevron.left.forwardslash.chevron.right`. An `AppTab` enum drives
`TabView(selection:)` and starts at `.code` (operator ruling 1B).

| State | Screen |
|---|---|
| `summary` nil, no error | centred `ProgressView` |
| `summary` nil, `refreshError` set | the error line and a "Try again" button |
| `codingChats` false | `ContentUnavailableView` "Coding Chat is not on this server yet", with an "Open Terminals" button |
| `codingChats` true | the list |

### D10 [planner-decided, board waived] Chat list
`CodingChatsView`, laid out as `ConductorChatsView`.
- Row card: `Theme.card`, border, 8 pt radius, at least 44 pt high.
  - Line 1: a 6 pt `needsYou` dot when unseen, the label, then status at the right in monospaced
    caption (`running` in `success`, others muted).
  - Line 2: last preview, two lines at most, muted. Left out when empty.
  - Line 3: `harness · folder · plan|build · age`, monospaced caption, muted. Age is from
    `AgeFormatter`.
- The dot has the accessibility label "New reply".
- Open chats first. Closed chats sit in a collapsed "Closed (n)" section, as in
  `ProjectDetailView`, and open read-only.
- Trailing swipe "Close", without full swipe, on a chat that is neither running nor closed. An
  alert asks "Close <label>?" and says "The worktree is kept."
- Toolbar: `square.and.pencil`, "New coding chat". The empty state has "New chat".
- After a create, the sheet closes and the new thread opens.

### D11 [planner-decided, board waived] New-chat sheet
`NewCodingChatSheet`, a `Form` styled as `NewSessionSheet`. Sections in order:
1. Tool: Claude Code, Antigravity, Codex. One that is not `chatReady` is disabled, "not ready".
2. Workspace: picker (Repository, New folder, Existing folder), then the repository picker and
   worktree toggle, or the path field.
3. Mode: Plan/Build segmented. With Build unavailable it shows Plan, is disabled, and the footer
   says "Build needs a worktree."
4. Model and effort (D4).
5. Label, optional.

"Start" is disabled while `draft.request` is nil. An error stays in the sheet. While creating,
Start is a spinner and the sheet cannot be dismissed.

### D12 [planner-decided, board waived] Thread
`CodingChatThreadView` with `CodingChatThreadModel`. Lifecycle (`.task`, `onDisappear`,
`scenePhase`) and scroll-follow copy `ChatThreadView`. The scroll trigger also covers the live
turn's part count and text length, without animation for text growth.

- **Rows.** User messages: `UserMessageBubble`. Assistant parts in order, full width:
  - text: `MarkdownBlocks.split`; paragraphs through `MessageText`, code in a box.
  - code box: `Theme.card`, border, 6 pt radius, 13 pt monospaced, horizontal scroll, selectable,
    with the language and a copy button on top.
  - compact: one centred caption, "Context compacted".
- **Tool card.** One line, `Theme.card`, border, 6 pt radius, 44 pt touch height: status mark,
  name (monospaced caption), then `path` or `inputSummary` cut in the middle, and a chevron.
  D14 sets the widths.
  - Mark: a small spinner when `!isFinished`; else a red `xmark.circle` when `isError`; else a
    muted `checkmark`. The order matters (see Context). VoiceOver reads the state.
  - A tap expands it to the full name, path, summary and result size, selectable.
  - Expanded ids live in a `Set` in the thread view, keyed by tool id, or by row and part index
    when the id is empty. So a card stays open when the live turn becomes the stored row.
- **Working line.** While a turn runs with no parts yet: spinner and "Working…".
- **Controls bar**, above the field: model menu, effort menu, spacer, Plan/Build segmented
  (116 pt, as the Terminal mode picker). The model name cuts in the middle.
  - Changes apply to the next turn, also when made during a turn.
  - With no options, the menus show the stored values and are disabled.
  - Without `buildAllowed`, the segment is disabled on Plan.
- **Composer row**: mic, `ComposerTextField`, send. While a turn runs, a red 44 pt Stop takes the
  send button's place. Drafting is still possible.
- **Closed chat**: "This chat is closed." replaces the bar and composer.
- **Failed first load**: the error line and "Try again".

### D13 [planner-decided, H3] Only a successful read or the stream ends a turn
Repairs finding 1, so that D7 and D12 hold after a failed wake. Line numbers are at `f9445bc`.

`deactivate()` stops the observer. It says nothing about the turn. Yet the failed-read path of
`CodingChatThreadCore.load()` (`:212-215`) then clears `liveTurn` and `chat.activeTurn`.

1. **Failed read.** Delete that block. A failed `load()` changes only `error`, `isLoading` and
   `hasLoaded`. `hasTurnRunning` and `canSend` need no change, and neither do the views: they
   already show Stop, block Send and block Open in Terminal from those two values.
2. **Turn accepted while inactive.** `send()` starts the follow only when active (`:239-249`).
   A 202 that arrives after `deactivate()` leaves no trace of the turn, so a failed wake shows
   Send again. After a 202, set `liveTurn = LiveTurn()` before `isSending` becomes false, active
   or not. The follow, when it starts, resets it as today.
3. **Stop on a turn that has finished.** Stop now stays visible on a last-known turn. The server
   answers 409 `no_turn_in_progress` when none runs (`agentic-conductor
   src/conductor/server/coding_chats.py:357-367 @ b36c9eb9c`). `stop()` treats that code as "ask
   again": it shows no error and calls `load()`. Other stop errors behave as today.

| Last known state | After a failed wake | After the next good read |
|---|---|---|
| turn running | Stop shown; Send and Terminal blocked; pending message kept | active: follows it again; finished: stored rows, Send back |
| `done` received, reload missing | reply kept, Send blocked, no Stop, Terminal allowed | stored rows, Send back |

Recovery is the existing "Try again" line, or the next wake. The first fix round cleared the
state because Send could stay blocked for ever. "Try again" now covers that.

In the second row Terminal is allowed because the server's own `done` event says the turn ended.
Send waits for the reload, as `testSendWaitsForReloadOfEndedTurn` already requires.

Rejected: a separate "unknown" turn state (each view would need a third branch for the same
result), an automatic retry timer after a failed wake (more requests, and "Try again" exists),
and clearing only for Send (the reviewer's option; the gate answer blocks Send too).

### D14 [planner-decided, board waived] Widths of the collapsed tool row
Repairs finding 2. Three rounds of `fixedSize`, `frame(maxWidth:)`, `layoutPriority` and
`ViewThatFits` each fixed one case and broke another. The `App/` target has no tests, so the
arithmetic moves to `ConductorCore`, as D3 does for the new-chat rules.

- New `Chat/ToolCardRowWidths.swift`, pure, with no SwiftUI import. Input: the ideal width of the
  name, the ideal width of the summary, and the width available to both. Output:
  - `name = max(0, min(nameIdeal, 180, available - min(summaryIdeal, 72)))`
  - `summary = max(0, available - name)`
- 72 pt is the room kept for a summary, about ten characters. A shorter summary keeps only its
  own width. An empty one keeps none.
- `ToolCallCard.collapsedRow` replaces its `HStack` and `ViewThatFits` with a small private
  `Layout` (iOS 16+; the target is 17). It has four subviews: mark, name, summary, chevron.
  - `available` is the row width less the mark, the chevron and three 8 pt gaps. Mark and
    chevron always get their ideal size.
  - Ideal widths come from `sizeThatFits(.unspecified)`. Name and summary are placed with the
    computed widths as their proposal, leading, centred vertically.
  - The summary `Text` is always present, also when empty, so there are always four subviews.
  - With a nil or infinite proposed width, the row uses the sum of the ideal widths and gaps.
- Both texts keep `lineLimit(1)` and middle truncation. Font, colours, padding, the 44 pt height
  and the expanded details stay as they are. The expanded card still shows the full name.

| Name / summary ideal | Available | Name | Summary |
|---|---|---|---|
| short 40 / 400 | wide 320 | 40 | 280 |
| short 40 / 400 | narrow 222 | 40 | 182 |
| long 600 / 400 | wide 320 | 180 | 140 |
| long 600 / 400 | narrow 222 | 150 | 72 |
| long 600 / 20 | narrow 222 | 180 | 42 |
| long 600 / 0 | narrow 222 | 180 | 42 |

222 pt is about a 320 pt phone, less 32 pt page padding, 20 pt card padding, mark, chevron and gaps.

Rejected: one more `HStack` with priorities (nothing on the Linux build hosts can prove it), and a
fixed 180 pt column (it wastes room beside short names, an earlier finding).

## Visual Delta

No board exists. The epic policy in the run context says `ui_design_board: waived`, so D9 to D12
are the reference.
- **Surfaces:** page `Theme.background`; rows, tool cards, code boxes and the composer bar
  `Theme.card`; bubbles and fields `Theme.elevated`.
- **Primitives:** D8's three, `MessageText`, `InlineErrorLine`, system menus and segmented
  pickers. Touch targets are 44 pt.
- **Removed:** nothing. The private bubble and composer code in `ChatThreadView` moves to D8.

Browser-behaviour guidance does not apply. This is native SwiftUI.

## Reuse

Search terms: `bubble`, `Composer`, `TextField`, `MessageText`, `ForegroundPoller`, `poller`,
`Speech`, `AVAudio`, `repos`, `repo_id`, `markSeen`, `unseenCount`, `Closed (`, `UIPasteboard`.
There were no hits for speech or audio, and no repository list client. The re-plan also searched PR #7
for `liveTurn`, `: Layout`, `ViewThatFits` and `ToolCallCard`: there is no other custom layout.

| Symbol | Where | Use |
|---|---|---|
| user bubble, composer field, send button | `App/Chat/ChatThreadView.swift` | refactored into D8 primitives |
| `MessageText` | `App/Chat/MessageText.swift` | reused for paragraphs |
| `CodingChatThreadCore` | `Chat/CodingChatThreadCore.swift` | extended (D3 effort rule, D5) |
| `CodingChatsCore` | `Chat/CodingChatsCore.swift` | extended (D2, D4) |
| `CodingChatThreadCore.load`, `send`, `stop` | `Chat/CodingChatThreadCore.swift` | corrected in place (D13) |
| `ToolCallCard.collapsedRow` | `App/Coding/ToolCallCard.swift` on PR #7 | row layout replaced (D14); its only user is `CodingMessageRow` |
| `MarkdownBlocks`, `LiveTurn` | `Chat/` | reused as they are |
| `ConductorAPIClient`, `LossyArray` | `Networking/`, `Models/` | client extended with `repos()` |
| `ForegroundPoller`, `AgeFormatter` | `Refresh/`, `Runs/` | reused |
| `AppSession` model ownership | `App/AppSession.swift` | extended (D1) |
| `ServerGate`, `InlineErrorLine` | `App/RootTabView.swift` | reused |
| `TerminalScreen`, `TerminalRoute` | `App/Terminals/` | reused as they are |
| `ConductorChatsView`, `NewSessionSheet` | `App/Conductor/`, `App/Terminals/` | pattern followed; left as-is |
| `TerminalKeybar` prompt composer | `App/Terminals/TerminalKeybar.swift` | left as-is; it writes to a PTY |

## Risks / Trade-offs

- **R1** The build hosts run Linux, with no Swift or Xcode. -> Compile and test proof is the
  `macos-15` CI job. The builder reads its log and fixes until it is green.
- **R2** The repo has no render recipe: no simulator script, no UI test target. -> The PR body
  says so under `## UI evidence` and gives a state-by-state check against D9 to D12. No recipe
  is invented here.
- **R3** Speech and audio cannot be proven in CI. -> The merge logic is unit tested, D6 pins the
  threading rule, and the PR lists the mic as not run on a device.
- **R4** The chat and its terminal can both write to one CLI session. -> The button is off while
  a turn runs. The server owns any stronger rule.
- **R5** After an app restart during a turn, the sent message is not shown until the turn ends,
  because the server has not stored it. -> Accepted. The live reply still shows.
- **R6** A create can outlast 60 s. -> D4 reloads the list, so the chat appears and the operator
  need not retry.
- **R7** After a failed wake, a chat whose turn has finished shows Stop until a read succeeds. ->
  Accepted. "Try again", the next wake or Stop itself (D13.3) reads the state again.
- **R8** D14's numbers are proven by unit tests, but not its rendering. -> The `Layout` only places
  what the tested function returns. Task 4.3 reads it against the D14 table, and the PR says it
  was not rendered.
- **R9** A send refused with `turn_in_progress` whose reload also fails still shows Send. -> Left
  as it is. It is not on the wake path of finding 1. A second send gets the same 409.
