# Design: coding-chat-ui-overhaul (HARN-4953)

All citations are at `origin/main @ 0a447f5`.

## Context

- **Approved board.** `docs/design/ios-ux-overhaul.html`, added by board commit `c94dcb72` on
  `docs/ios-ux-overhaul-board`. `git diff origin/main c94dcb72 -- docs/design` is empty, so the board on `main`
  is the approved one. The board has no PNG files; it is an HTML board. The regions this ticket owns are in
  `#screen-thread` (lines 579-672), the composer (lines 831-848) and the New Coding Chat sheet (lines 941-967).
- **Markdown today.** `MarkdownBlocks.split` (`Packages/ConductorCore/Sources/ConductorCore/Chat/MarkdownBlocks.swift:14`)
  returns only `.paragraph` and `.code`. `CodingMessageRow.textBlocks` (`App/Coding/CodingMessageRow.swift:46`)
  sends each paragraph to `MessageText`, which parses with `.inlineOnlyPreservingWhitespace`
  (`App/Chat/MessageText.swift:25`). Headings, lists, quotes and tables show raw.
- **Tool calls today.** Each `.tool` part is its own `ToolCallCard` (`App/Coding/CodingMessageRow.swift:33`).
  Expansion is a `Set<String>` of tool keys in the thread view (`App/Coding/CodingChatThreadView.swift:18`).
  `CodingToolCall` has `name`, `path`, `inputSummary`, `isFinished`, `isError`, `resultChars`
  (`Models/CodingChatModels.swift:395`). It has no duration.
- **Live signal today.** `showsWorkingLine` (`CodingChatThreadView.swift:197`) is true only while a turn runs
  and the live turn has no parts. Once output streams it disappears.
- **Turn start.** `CodingActiveTurn.startedAt` (`Models/CodingChatModels.swift:113`) comes from the chat view.
  After `send` the core sets `liveTurn = LiveTurn()` (`CodingChatThreadCore.swift:243`) but the summary's
  `activeTurn` is the stale pre-send value until a reload.
- **Plan/Build today.** The thread composer has a segmented `modePicker` (`CodingChatThreadView.swift:429`);
  the New Coding Chat sheet has `modeSection` (`App/Coding/NewCodingChatSheet.swift:194`). The draft defaults
  `mode` to `.build` (`CodingChatDraft.swift:23`), `selectWorkspace(.folder)` sets `.plan`
  (`CodingChatDraft.swift:129-132`) and `request` sends `.plan` when `buildAvailable` is false
  (`CodingChatDraft.swift:78`). The thread seeds `turnOptions.mode` from the chat and forces `.plan` when
  `build_allowed` is false (`CodingChatThreadCore.swift:325-335`).
- **Dictation today.** `App/Coding/SpeechDictation.swift` (only user: `CodingChatThreadView`),
  `Chat/DictationText.swift` (only user: `SpeechDictation`), `DictationTextTests.swift`, and two usage strings
  in `project.yml:49-50`.
- **Composer field.** `ComposerTextField` (`App/Chat/ChatPrimitives.swift:36`) is shared with the Conductor chat
  (`App/Chat/ChatThreadView.swift`). It has no focus binding.
- **Snapshots.** `UITests/ScreenshotTests.swift` captures 8 screens per theme for `notion-light` and
  `catppuccin-frappe`, plus `catppuccin-frappe-switched-nord-code-chats` = 17. `.github/workflows/ci.yml:200-212`
  checks the names and prints "of 17". `AGENTS.md` says "17 named PNG files". Fixtures are in
  `App/UIFixtures.swift`; `FixtureTransport` answers `send` by path and inherits the default `lines`
  (`Networking/HTTPTransport.swift:74`), which replays a body and finishes.

## Goals / Non-Goals

**Goals:**
- Block Markdown parsing in ConductorCore and themed rendering in the Coding Chat thread.
- Consecutive tool calls grouped into one collapsible card with a summary header.
- A status row that stays for the whole running turn, with a label and an elapsed timer.
- No Plan/Build control and no dictation anywhere in the app.
- Keyboard dismissal by drag, tap and a "Hide keyboard" button.
- Updated Simulator snapshots in both themes, including a live-turn screen.

**Non-Goals:**
- The Conductor (operator) chat screen (`ChatThreadView`). It keeps inline `MessageText`.
- Other board regions: the model pill and Model & Effort sheet, the Context inspector sheet, the queued
  follow-up list and "Queue a follow-up…" composer, the New Coding Chat sheet layout beyond removing the mode
  section. They are not in this ticket's description. The existing model and effort menus stay.
- Any server or API change. Removing the `mode` field from requests.

## Decisions

### D1 [planner-decided, H3] Markdown block model

`MarkdownBlock` gains cases; `.paragraph` and `.code` keep their shape so existing tests keep passing:

```swift
public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)          // 1...6, from ATX "#" lines
    case list(ordered: Bool, items: [MarkdownListItem])
    case quote(String)                              // "> " stripped, lines joined with "\n"
    case table(header: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case rule                                       // ---, ***, ___ (3+ chars, spaces allowed)
    case code(language: String?, text: String)
}
public struct MarkdownListItem: Sendable, Equatable { public let level: Int; public let number: Int?; public let text: String }
public enum MarkdownTableAlignment: Sendable, Equatable { case leading, center, trailing }
```

Rules, line based, in the existing single pass:
- Fences win first, exactly as today.
- An ATX heading is 1-6 `#` then a space (or end). Trailing `#`s are dropped.
- A list item is `-`, `*`, `+` or `N.`/`N)` followed by a space. `level` is leading spaces / 2 (tabs count 4
  spaces), capped at 3. A non-blank, non-marker line that follows an item and is indented is a continuation
  joined to the item's text with a space. Ordered and unordered items do not mix in one block; a change of
  kind at level 0 starts a new block. A blank line ends the list.
- A quote is a run of lines starting with `>`.
- A table is a header row containing `|`, followed by a delimiter row of `:?-+:?` cells. Following rows
  containing `|` are body rows. Leading and trailing pipes are optional; cells are trimmed; `\|` stays a literal
  pipe; rows are padded or cut to the header width. Without a valid delimiter row the lines are a paragraph.
- A thematic break line is a rule. A `---` directly under paragraph text (setext heading) is treated as a
  rule too; setext headings are not supported.
- Inline syntax stays text inside each case; the app renders it with `AttributedString`
  `.inlineOnlyPreservingWhitespace`, the same as `MessageText.attributedText`.

Rejected: (a) `AttributedString(markdown:)` with `.full` syntax: it returns presentation intents that SwiftUI
`Text` ignores (no list markers, no table layout), and it cannot be tested on Linux CI per `AGENTS.md`
("Zero UIKit/SwiftUI dependency inside ConductorCore so unit tests run cleanly via `swift test` on both macOS and
Linux CI"). (b) A third-party Markdown package (swift-markdown, MarkdownUI): a new dependency for a bounded
subset; the repo has none today (`Packages/ConductorCore/Package.swift`). (c) A recursive block tree (quotes or
list items containing blocks): more code than chat replies need; a quote renders its text with inline syntax.

### D2 [planner-decided, H3] Block rendering

A new `App/Coding/MarkdownBlockView.swift` renders one `MarkdownBlock`; `CodingMessageRow.textBlocks` switches
to it and the existing private `CodeBlockView` moves into the new file unchanged. Tokens only, per `AGENTS.md`
("Views read `Theme.*` tokens and never use literal colours"):
- heading: `.title3`/`.headline`/`.subheadline` semibold for levels 1/2/3+, `Theme.foreground`.
- list: one row per item, marker (`•` or `N.`) in `Theme.mutedForeground` with a fixed-width column,
  `12 pt * level` leading inset, item text via `MessageText`.
- quote: 3 pt bar in `Theme.border`, text in `Theme.mutedForeground`.
- table: horizontal `ScrollView` containing a `Grid`; header row semibold on `Theme.accent`, 1 pt
  `Theme.border` cell borders, cells use `MessageText` styling at `.footnote`, numeric-looking cells are not
  special-cased. Board `md-table`, lines 622-629.
- rule: 1 pt `Theme.border` divider.
- code: the existing `CodeBlockView` (language label + copy button), board `code-box`, lines 630-637.

`MessageText` gains no API; the table cell and list text reuse `MessageText(text:)` and its link policy.

### D3 [planner-decided, H3] Tool groups and their summary wording

New `Packages/ConductorCore/Sources/ConductorCore/Chat/CodingToolGroups.swift`:

```swift
public enum CodingPartGroup: Sendable, Equatable {
    case text(String, partIndex: Int)
    case tools([CodingToolCall], firstPartIndex: Int)
    case compact(trigger: String, partIndex: Int)
}
public enum CodingToolGroups {
    public static func group(_ parts: [CodingPart]) -> [CodingPartGroup]   // consecutive .tool parts merge
    public static func summary(_ tools: [CodingToolCall]) -> String        // header text
    public static func isRunning(_ tools: [CodingToolCall]) -> Bool        // any !isFinished
}
```

Header wording:
- Finished: count tools by verb class, joined with ", " in first-seen order, first word capitalised:
  `Read` → "read N file(s)"; `Edit`/`MultiEdit`/`Write`/`NotebookEdit` → "edited N file(s)";
  `Bash` → "ran N command(s)"; `Grep`/`Glob` → "searched N time(s)"; `WebFetch`/`WebSearch` →
  "fetched N page(s)"; any other name → "used <Name>" (+ " N×" when N > 1). Example: "Read 3 files, ran 1 command".
  Board line 589 says "ran 1 check"; "command" is used because the app cannot tell a check from any other Bash call.
- Running: "<Gerund> <target> · N steps", where the last unfinished tool gives the gerund
  (Read → "Reading", the edit class → "Editing", Bash → "Running", Grep/Glob → "Searching", the fetch class →
  "Fetching", other → "Running <Name>") and the target is the last path component of `path`, else
  `inputSummary` cut to 40 characters, else nothing. " · N steps" is added when N > 1. Board line 646.
- Status mark: running → pulse; any `isError` → `xmark.circle` in `Theme.destructive`; else `checkmark` in
  `Theme.success`.

A group with one tool is still a group card, so a stored and a live turn look the same.

Rejected: (a) the board's per-group duration ("3.4s", line 590): `CodingToolCall` has no timing and the stream
`tool`/`tool_result` events carry none (`CodingTurnStream.swift:6-7`); live-only client timing would show on live
turns and vanish on reload. It is a kept difference, written in the PR's `## UI evidence`. (b) grouping across
text parts: it would reorder the transcript.

### D4 [planner-decided, H3] Group expansion state

`CodingMessageRow` renders `.tools` groups with a new `ToolGroupCard` (in `ToolCallCard.swift`). The group key
is `"group-\(rowIndex)-\(firstPartIndex)"`. The thread view keeps `@State groupOverrides: [String: Bool]`; a
group is expanded when `groupOverrides[key] ?? isRunning`. So a running group is open (board line 643 `open`),
a finished one closed (board line 586), and a user tap wins either way. Rows inside the group keep the
existing per-tool `expandedTools` set and `ToolCallCard` content, drawn without its own card background
(new `isEmbedded` flag) so the group is one card on `Theme.card`. Copied pattern: the existing
`expandedTools`/`toggleTool` in `CodingChatThreadView.swift:290-296`.

### D5 [planner-decided, H3] Turn start time and status row

Core: `CodingChatThreadCore.State` gains `public var turnStartedAt: Date?`. `CodingChatThreadCore.init` gains
`now: @escaping @MainActor () -> Date = { Date() }`, copied from the injected `sleep` closure pattern
(`CodingChatThreadCore.swift:114-118`).
- `send` success sets `turnStartedAt = now()`.
- `applyView` sets `turnStartedAt = view.activeTurn?.startedAt ?? (view.activeTurn != nil ? (state.turnStartedAt ?? now()) : nil)`.
  A reload mid-turn takes the server time; an idle view clears it.

New `Packages/ConductorCore/Sources/ConductorCore/Chat/CodingTurnStatus.swift`:
- `label(for live: LiveTurn?) -> String`: last part an unfinished tool → "Running <name>…"; last part text →
  "Writing…"; else "Working…".
- `elapsedText(_ seconds: TimeInterval) -> String`: `"<s>s"` under 60, `"<m>m <ss>s"` under an hour,
  `"<h>h <mm>m"` above. Negative clamps to "0s".

App: a `CodingStatusRow` at the end of the transcript `LazyVStack`, shown while `state.hasTurnRunning`, replacing
the "Working…" line (`showsWorkingLine`). It is a pulse dot (`Theme.primary`, `.symbolEffect(.pulse)` on a
`circle.fill`), the label in `.footnote` `Theme.mutedForeground`, and the timer right-aligned in monospaced
`.caption`, driven by `TimelineView(.periodic(from: .now, by: 1))`. With no `turnStartedAt` the timer is hidden.
Board `stream-row`, lines 655-659. It sits in the transcript, not pinned above the composer, so it scrolls with
the live output as on the board; the existing auto-scroll keeps it in view while at the bottom.

Rejected: (a) pinning the row above the composer: the board puts it in the transcript under the live group.
(b) A shimmer animation on the label (board `shimmer`): `.symbolEffect` on the dot gives the live cue with less
code; the kept difference is written in `## UI evidence`. (c) Using `chat.activeTurn.startedAt` only: it is
stale after `send` until a reload.

### D6 [planner-decided, H3] Plan/Build removal and the mode sent

- Remove `modePicker` and the mode part of `controlsBar` from `CodingChatThreadView`, and `modeSection` from
  `NewCodingChatSheet`. Remove `selectMode` from the app's `CodingChatThreadModel` (no caller remains).
- New chats: the mode follows the workspace, as the defaults already did: repository with worktree → build,
  new folder → build, existing folder → plan, repository without worktree → plan. Today `selectWorkspace(.folder)`
  sets `mode = .plan` and nothing sets it back, which was harmless with a picker but would strand a draft in
  plan after the user picks a folder and then a repository. Fix: `selectWorkspace` sets
  `mode = (workspace is .folder) ? .plan : .build`; `request` keeps the `buildAvailable` check.
- Existing chats: unchanged. `turnOptions.mode` is still seeded from the chat and forced to `.plan` when
  `build_allowed` is false (`CodingChatThreadCore.swift:325-335`), and each turn still sends it.
- Core `CodingChatThreadCore.selectMode` and `CodingMode` stay: they are API models and are covered by
  `testBuildDisallowedChatForcesPlanAndBuildAllowedKeepsChosenMode`.

Rejected: (a) always sending `.build`: the server's `build_allowed` gate exists for a reason and the client
already honours it. (b) Omitting `mode` from requests: changes the wire contract for no gain. (c) Switching
existing plan chats to build: changes how running chats behave without the user asking.

### D7 [planner-decided, H3] Dictation removal

Delete `App/Coding/SpeechDictation.swift`, `Chat/DictationText.swift`, `DictationTextTests.swift`, the
`NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` keys (`project.yml:49-50`), the mic
button and every `dictation` reference in `CodingChatThreadView`. No other file uses them
(`git grep -n -E 'SpeechDictation|DictationText' origin/main` lists only these). The usage strings go because
the app no longer asks for the microphone; keeping a usage string for an unused API is an App Store review flag.

### D8 [planner-decided, H3] Keyboard collapse

- `CodingChatThreadView` holds `@FocusState private var composerFocused: Bool` and applies
  `.focused($composerFocused)` to the `ComposerTextField` at the call site. `ComposerTextField` itself does
  not change, so the Conductor chat is not touched.
- Transcript `ScrollView`: `.scrollDismissesKeyboard(.interactively)`, and
  `.simultaneousGesture(TapGesture().onEnded { composerFocused = false })` so taps still reach tool rows and
  links.
- `controlsBar` (now model menu, effort menu, spacer) gets a trailing "Hide keyboard" button, shown only while
  `composerFocused` is true: `Label("Hide keyboard", systemImage: "keyboard.chevron.compact.down")`, `.caption`,
  44 pt tall hit area. Board `kb-btn`, lines 843-845.
- No browser behaviour is involved (native SwiftUI); the `modern-web-guidance` guides do not apply.

### D9 [planner-decided, H3] Snapshots and fixtures

- `UIFixtures.routes`: the `chat-1` thread's assistant row gets parts: a tool run (Read ×3, Bash ×1, finished),
  then a text part holding a heading, a paragraph that keeps the exact sentence "A test expects an old colour. I
  changed the test and the build passes." (the existing UI test waits for it), a bullet list, a pipe table and a
  fenced `swift` block. Add `/api/v1/coding-chats/chat-2` (the running fixture chat) with one stored user row,
  `active_turn` `{turn_id, state: "running", started_at: now-8s, stream: "/api/v1/coding-chats/chat-2/turns/turn-1/stream"}`.
- `FixtureTransport` overrides `lines(_:)`: for a path in a new `streams` table it yields the fixture NDJSON lines
  (a finished `Read` tool, then an unfinished `Edit` tool, the JSON shapes in `CodingTurnStreamTests`) and
  keeps the stream open until the task is cancelled, so the live state stays still for the screenshot; any other
  path falls back to `send`. Without this the default `lines` finishes, the core reloads, sees the active turn
  again and replays in a loop.
- `ScreenshotTests.captureScreens`: after `coding-thread`, assert the "Hide keyboard" button is absent, tap the
  composer, assert it exists, tap it, assert it is gone. Then go back, open "Review the release notes", wait for
  the status row text "Running Edit…", capture `coding-thread-live`.
- `ci.yml`: add `coding-thread-live` to the screen list and change "of 17" to "of 19". `AGENTS.md`: "17 named PNG
  files" → "19".

## UI change gate

- **Approval:** the board `docs/design/ios-ux-overhaul.html` is on `origin/main` and equals board commit
  `c94dcb72`. The ticket names it. Changed screens and their board regions:
  - Coding thread → `#screen-thread` (lines 579-672) and `#composer` (lines 831-848).
  - New Coding Chat sheet → `#sheet-new-chat` (lines 941-967), only the "No Plan/Build" part.
- **Render recipe:** the repo's recipe is `UITests/ScreenshotTests.swift`, run by CI on `macos-15`, which uploads
  `ios-simulator-screenshots` (`AGENTS.md`, `ci.yml:163-225`). The build hosts are Linux, so the coder reads
  the PNGs from the PR's CI artifact (`gh run download <run-id> -n ios-simulator-screenshots`).

## Visual Delta

The board is HTML only, with no reference PNGs; the delta below comes from its markup and CSS variables.

- **Surface elevation.** Transcript on `Theme.background` (board `--background`); tool group card and table on
  `Theme.card` with a `Theme.border` stroke (board `.tool-group`, `.md-table`); the code box keeps `Theme.code`
  with a `Theme.border` stroke (board `.code-box`, existing `CodeBlockView`); the
  composer bar stays on `Theme.sidebar` (`CodingChatThreadView.swift:316`). Table header row on
  `Theme.accent`. Do not flatten the group card onto the background.
- **Primitives and heights.** Existing `UserMessageBubble`, `ComposerTextField`, `ComposerSendButton`,
  `InlineErrorLine` and `CodeBlockView` are reused. Tool rows and the group header keep the 44 pt minimum tap
  height (`ToolCallCard.swift:49`); the Hide keyboard button is a 44 pt hit area with caption text.
- **Legacy visuals removed.** The Plan/Build segmented control (thread and sheet), the mic button and its
  error line, the standalone per-tool cards outside groups, and the "Working…" `ProgressView` line.
- **Board elements per region, owned here:** user bubble (existing), grouped tool run with header, chevron and
  expandable rows, rendered Markdown (h3, paragraph with bold and inline code, list, table, code box with
  Copy), live tool group, stream row with timer, Hide keyboard button. **Not owned here** (no sibling ticket
  named; outside this ticket's description): queued follow-up list, model pill + Model & Effort sheet,
  Context sheet, the New Coding Chat sheet's harness segment and model card layout.
- **Kept differences:** group duration (D3), label shimmer (D5).

## Reuse

Searched: `git grep -n -E 'MarkdownBlock|MessageText|ToolCallCard|expandedTools|Working…|Dictation|Speech|CodingMode|selectMode|FocusState|scrollDismissesKeyboard|startedAt|TimelineView' origin/main -- App Packages UITests`.

- `MarkdownBlocks` / `MarkdownBlock` — **extended** (D1).
- `MessageText` — **left as-is**, reused for inline text inside blocks (D2).
- `CodeBlockView` (private in `CodingMessageRow.swift`) — **moved** unchanged into `MarkdownBlockView.swift`.
- `ToolCallCard` — **extended** with `isEmbedded`; `ToolCallRowLayout` and `ToolCardRowWidths` reused as-is.
- `expandedTools` / `toggleTool` — **left as-is**; group state copies its pattern (D4).
- `CodingChatThreadCore` — **extended** with `turnStartedAt` and `now` (D5). `selectMode` left as-is (D6).
- `CodingActiveTurn.startedAt` — reused (D5). `AgeFormatter` (`Runs/AgeFormatter.swift`) formats "ago" ages
  for lists, not a running timer; left as-is, the timer formatter is separate.
- `CodingChatDraft.selectWorkspace` — **edited** (D6).
- `SpeechDictation`, `DictationText` — **removed** (D7).
- `ComposerTextField` — **left as-is**; focus applied at the call site (D8).
- `FixtureTransport` — **extended** with `lines` (D9).
- Sibling views: the Conductor `ChatThreadView` has its own inline `MessageText` rendering and no tool calls;
  no duplicated primitive to extract.

## Tests

Unit tests only, in ConductorCore (`swift test`), per the operator rule. No integration test: the wiring is
covered by the Simulator screenshot run CI already does on every PR.

## Risks / Trade-offs

- **R1** A hand-rolled parser mis-reads edge cases (a `|` in prose, `1.` at the start of a sentence) -> tables
  need a valid delimiter row; list items need a space after the marker; anything else stays a paragraph, which
  is today's behaviour.
- **R2** Linux CI cannot render SwiftUI, so view mistakes show only in the macOS CI build and screenshots ->
  the last task reads the CI PNGs against the board.
- **R3** The fixture stream that never ends could hang a test -> it ends on task cancellation; the core cancels
  its follow task on `deactivate` when the view disappears.
- **R4** `TimelineView` re-renders the row each second -> only the small status row is inside it.
- **R5** HARN-4950 (running) also edits `NewCodingChatSheet.swift` and may edit `CodingChatDraft.swift`. Neither
  ticket reads the other's output, so it is not a dependency (conductor-ops DR7); a textual merge conflict is
  possible -> rebase on `main` before the PR and keep both changes.
