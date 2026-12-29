# Proposal: coding-chat-ui-overhaul (HARN-4953)

## Why

The Coding Chat thread on iOS still shows raw Markdown (`#`, `|`, `-`) because only fenced code is split out
and every other block goes through `AttributedString` inline parsing. Each tool call is its own card, so a long
turn is a wall of cards. The only live signal is a "Working…" line that disappears as soon as the first part
streams. The composer still carries the Plan/Build picker and a dictation mic, and there is no way to put the
keyboard away. The approved board (`docs/design/ios-ux-overhaul.html`, board commit `c94dcb72`, byte-identical on
`origin/main`) fixes all of these. This change builds the Coding Chat thread part of that board.

## What Changes

- **Block Markdown in ConductorCore.** `MarkdownBlocks.split` grows from paragraph + fenced code to headings,
  bullet and numbered lists (with nesting level), block quotes, pipe tables and thematic breaks. Inline syntax
  (bold, italic, inline code, links) stays with `AttributedString` inside each block. New unit tests.
- **Block rendering in the app.** `CodingMessageRow` renders each block kind with theme tokens (heading sizes,
  list markers, quote bar, a bordered table with a header row, the existing code box).
- **Grouped, collapsible tool calls.** Runs of consecutive tool parts in one assistant message become one group
  card. The header summarises the run ("Read 3 files, ran 1 command"); a live group shows what is running and
  the step count. Each row inside still expands to its details. A pure grouping + summary helper lives in
  ConductorCore with unit tests.
- **Persistent live status row.** While a turn runs, a status row stays under the transcript with a pulse, a
  label ("Running Edit…", "Writing…", "Working…") and an elapsed timer from the turn start. It replaces the
  "Working…" line that vanished once output arrived.
- **Remove Plan/Build UI.** The mode picker goes from the thread composer and from the New Coding Chat sheet.
  The mode a new chat is created with follows the workspace (build when a worktree or new folder is used, plan
  otherwise), as the defaults already did; an existing chat keeps the mode it has.
- **Remove dictation.** The mic button, `SpeechDictation`, `DictationText` (+ tests) and the microphone and
  speech usage strings in `project.yml` go.
- **Keyboard collapse.** Dragging the transcript dismisses the keyboard interactively, tapping the transcript
  dismisses it, and a "Hide keyboard" button shows in the composer bar while the composer has focus.
- **Simulator snapshots.** The fixture coding thread gains rich Markdown and a finished tool group; a new
  running fixture chat shows a live tool group and the status row. A new `coding-thread-live` screenshot is
  captured for `notion-light` and `catppuccin-frappe` (17 → 19 PNG files); CI and `AGENTS.md` are updated.

## Impact

- `Packages/ConductorCore`: `Chat/MarkdownBlocks.swift`, new `Chat/CodingToolGroups.swift`,
  `Chat/CodingChatThreadCore.swift` (turn start time), `Chat/CodingChatDraft.swift` (mode follows workspace),
  removal of `Chat/DictationText.swift`; tests alongside.
- `App/Coding/*`: thread view, message row, tool card, new-chat sheet, thread model; removal of
  `SpeechDictation.swift`. `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`,
  `project.yml`, `AGENTS.md`.
- No API or server change. The Conductor (operator) chat screen is untouched.
