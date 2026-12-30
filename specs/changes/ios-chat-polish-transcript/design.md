## Context

All iOS facts are from `origin/main @ 6003d7f`. Server facts are from the read-only checkouts of `agentic-conductor @ be5f96d` and `chat-engine-py` `origin/main`.

**Approved board:** `docs/design/ios-chat-polish-preview.html` on `docs/ios-chat-polish-board` @ `d2fd3396c721f2aba1f99a9a6e6791d03fa8875e`. It has no reference PNG, so this plan was written from Chrome renders of all four screens in `catppuccin-frappe` and `notion-light`.

Current state:

- `App/Coding/MarkdownBlockView.swift` `heading` uses `.title3`, `.headline`, `.subheadline`. Body is `.body` (17 pt), so H3 (15 pt) is smaller than body.
- `App/Chat/ChatPrimitives.swift:32` fades a pending bubble to 60%.
- `CodingMessageRow.groupView` and `toggleGroup` in both thread views default a group to `groupOverrides[key] ?? isRunning`.
- `CodingToolGroups.verbClass` knows only Claude's PascalCase names. Other tools become `used read_file 3×`.
- `CodingToolCall` drops `inputText` and `resultText`. `CodingTurnEvent` also drops `resultChars`.

Server wire facts:

- A live `tool` event carries `inputText`. A `tool_result` event carries `resultChars`, `resultText` and `inputText` (`tool_enricher.py` `enrich_tool`, `enrich_result`; `chat_engine/events.py` `ToolEvent`, `ToolResultEvent`).
- A stored tool part keeps every one of those keys (`chat_engine/service/messages.py` `TurnMessages.add`).
- `inputText` has two forms (`tool_preview.py` `tool_input_text`). A tool with `command` or `CommandLine` gives the raw command string. Any other tool gives compact JSON.
- `inputText` is cut at 500 characters and `resultText` at 2000. A cut text ends with `…`, so a cut JSON `inputText` **does not parse**.
- Both texts are redacted on the server before the cut.
- Codex tools are named `command_execution` and `file_change`; `file_change` input holds `changes[].path`. An Antigravity MCP call arrives as `mcp__<server>__<tool>`.

## Goals / Non-Goals

**Goals:** required changes 3, 4, 5 and 6 of HARN-5173, for Coding Chat and Epic Chat, plus the type scale and the pending bubble in Conductor Chat.

**Non-Goals:**

- Required changes 1, 2 and 7. They are Part 2 (see Split).
- Type sizes in the Brief, Sessions and Context sheets, and in the chat lists. The board does not show them.
- Any server change.

## Split

The whole ticket touches about 43 files and an estimated 2,000 lines or more. That is over the 40-file cap, so it is two ordered parts. Part 1 is about 27 files.

| Board region | Owner |
|---|---|
| User bubble, markdown text, speaker header | Part 1 |
| Tool group header, tool rows, tool detail box | Part 1 |
| Status line | Part 1 |
| Epic title, brief count and context pill text sizes | Part 1 |
| Queue tray and queued card (QUEUED, Edit, ✕) | Part 2 |
| Composer card, Model and Effort triggers, Stop, Send | Part 2 |
| Model sheet and Effort sheet, cache notes | Part 2 |
| New Coding Chat form | Part 2 |
| Type Scale screen | Part 1 defines the scale; each part applies it to its own regions |
| Simulated keyboard, review bar | Preview only. Not built |

Part 2 is declared as `composer-pickers-queue`, blocked by HARN-5180. Until it lands, the old composer and the old queued cards stay as they are.

## Visual Delta

- **Surfaces:** page `Theme.background`; tool group and detail rows on `Theme.card`; detail box and range badge on `Theme.code`; both with a 1 pt `Theme.border`. The status line has no surface.
- **Shared primitives:** `UserMessageBubble`, `MessageText`, `ToolStatusMark`, `PulseDot`, `CodingStatusRow` and `ToolGroupCard` stay shared by Coding and Epic Chat. The group header is 38 pt high on the board. Keep the 44 pt touch height that the app uses now.
- **Remove:** the 60% fade, the `.title3` / `.headline` / `.subheadline` headings, the auto-opening group, the tool-name lists, the bordered card around the coding status row, and the second `Text(tool.name)` inside the detail.
- **Bubble:** radius 16 / 16 / 4 / 16 (now 14), padding 13 by 9. The colours do not change.

## Decisions

### D1 [planner-decided, H3] One `ChatTextStyle` with a scaling modifier

New `App/Chat/ChatTypography.swift` holds `enum ChatTextStyle` and `View.chatFont(_:weight:mono:)`.

| Style | Size | Default weight | Used for |
|---|---|---|---|
| `h1` | 19 | semibold | Markdown H1 |
| `h2` | 17 | semibold | Markdown H2 |
| `h3` | 15.5 | semibold | Markdown H3 and deeper |
| `body` | 15 | regular | Paragraphs, lists, quotes, user bubble |
| `control` | 13 | medium | Tool group header, table cells, buttons, pills |
| `code` | 13 | regular, mono | Code blocks and inline code |
| `meta` | 12 | regular | Timestamps, status line, tool rows and details, notices |
| `badge` | 11 | regular, mono | Range badge, code language, QUEUED |

The modifier keeps each size in a `@ScaledMetric` relative to a matching text style. The sizes above are the values at the default text size.

Rejected: `.font(.system(size:))`, because the text that uses `.body` today follows the iOS text size setting and would stop doing so. Rejected: `UIFontMetrics` in a static property, because it does not follow a live change or a `dynamicTypeSize` limit.

### D2 [planner-decided, H3] One markdown text view

`MessageText` takes a style and a colour, and `InlineMarkdownText` in `MarkdownBlockView.swift` is deleted. They are the same view with different fonts. Inline code runs get 13 pt mono and a `Theme.code` background, set on the `AttributedString` runs whose `inlinePresentationIntent` contains `.code`.

SwiftUI `Text` cannot draw a border around a run, so inline code has the board's background without its border. State this as a kept difference in `## UI evidence`.

### D3 [planner-decided, H3] `CodingToolKind` owns the name mapping

New `Chat/CodingToolKind.swift` has the kinds `read`, `edit`, `command`, `search`, `fetch` and `other`, plus `displayName(_:)`. Groups and details both use it. The private `VerbClass` is removed.

| Kind | Names |
|---|---|
| read | `Read`, `read_file`, `view_file` |
| edit | `Edit`, `MultiEdit`, `Write`, `NotebookEdit`, `edit_file`, `write_file`, `write_to_file`, `replace_file_content`, `file_change` |
| command | `Bash`, `run_command`, `command_execution` |
| search | `Grep`, `Glob`, `grep_search`, `find_by_name`, `list_dir`, `search`, `batch_search` |
| fetch | `WebFetch`, `WebSearch`, `search_web` |
| other | everything else |

- MCP names have two forms. `mcp__<server>__<tool>` gives the text after the last `__`. `mcp_<server>_<tool>` gives the text after the second `_`.
- An MCP tool is looked up by that short name. It is also a search when the full name ends with `_search`. This covers a server name that contains `_`.
- `displayName` is the short name for an MCP tool and the raw name otherwise. The board shows `batch_search`.

The Antigravity names beyond the ticket's list come from `owner_guard.py` and `role_guard.py` in `agentic-conductor`.

### D4 [planner-decided, H3] Count-first summary counts calls

`CodingToolGroups.summary` returns a value with `count` (`4 steps`) and `detail` (`3 reads, 1 search`), because the board draws them in two colours. It also has a joined `text` for accessibility.

- **Live:** `<done> done, <n> running`. It omits a part that is zero. A group between two calls reads `4 steps · 4 done`. The caller passes `isRunning`, which stays true for the last group of a live turn.
- **Complete:** kinds in order of first appearance, `other` last. Nouns: read(s), edit(s), command(s), search(es), fetch(es), other.
- A failed call counts as done. The red mark on the header already shows the failure.

The current code counts distinct files. That rule is dropped: with it, `4 steps · 1 read` would not add up.

### D5 [planner-decided, H3] `ToolDisclosure` holds the open state

New `Chat/ToolDisclosure.swift` is an `Equatable` struct with two private sets: open groups and open tools. Both start empty, so every group starts collapsed. Both thread views hold one `@State` value and drop their copies of `toggleTool` and `toggleGroup`. `CodingMessageRow` compares it in `==`, as its comment requires.

A group that the operator opens stays open while calls arrive. Rejected: only changing `?? isRunning` to `?? false` in three places, because the default could then not be unit tested and the two views could drift.

### D6 [planner-decided, H3] `CodingToolDetail` parses, the view only draws

New `Chat/CodingToolDetail.swift` is built from a `CodingToolCall` and gives `name`, `target`, `rangeBadge`, `rows` (label and value) and `preview`.

**Reading fields.** Keys are matched without case and without `_`, so `Path`, `AbsolutePath`, `file_path`, `TargetFile`, `StartLine` and `start_line` all work.

1. Text that starts with `{` is decoded as a JSON object.
2. When that fails, because the text was cut, a scan reads each **complete** `"key":"value"` and `"key":number` pair. A value that was cut is skipped.
3. Any other text is the raw command for a `command` tool, and raw input for the rest.
4. A field missing from `inputText` falls back to `path`, then `inputSummary`.

**Line range.** `StartLine` and `EndLine`, or Claude's `offset` and `limit` (`offset` to `offset + limit - 1`). Both ends give badge `L1–172` and row `Lines 1–172`. Only a start gives `L40+` and `From line 40`. No start gives no badge and no row. Values below 0 and an end before its start give no range.

| Kind | Row target | Detail rows |
|---|---|---|
| read, edit | File name | `Path` (full path), `Range` |
| edit with `changes` | First file name, ` +N` for the rest | `Path`, one path on each line |
| command | Command, first line | `Cmd` |
| search | `<query> in <path>` | `Query`: `<query> (path: <path>)` |
| fetch | URL or query | `URL` or `Query` |
| other | `inputSummary` | `Input`: the raw `inputText` |

- `queries` shows its first entry and ` +N`; the detail row lists all. `pattern` and `query` are the single forms.
- Every kind then adds `Status` (`Running…` or `Failed`) when it applies, and `Result` when `resultChars` is known.
- `Result` is `4,812 chars`. It adds ` · 172 lines` only when `resultText` does not end with `…`, because the line count of a cut text is wrong. Zero is `No output`.
- `preview` is `resultText`. The view shows it in 12 pt mono, at most 96 pt high, and scrolls inside that box.

The board's sample shows `(full file)`, `172 lines` for a 4,812 character file, and `6 matches`. The wire does not carry these facts, so the app does not show them. State this as a kept difference.

### D7 [planner-decided, H3] Live events carry the text with default values

`CodingTurnEvent.tool` gains `inputText: String? = nil`. `.toolResult` gains `resultText`, `resultChars` and `inputText`, all nil by default. `CodingToolCall.init` gains the two text fields at the end, nil by default. Current call sites and tests still compile. `LiveTurn.apply` merges a result into its tool and keeps the call's own `inputText` when it has one. Decoding stays lenient: a value of the wrong type is nil.

### D8 [planner-decided, H3] One status line

`CodingStatusRow` draws one plain 12 pt row: pulse, label, elapsed time in mono at the right edge. The card form is deleted.

- Coding Chat: `Working · 5 tool calls`, `Working · 1 tool call`, or `Working` before the first call. The changing `Running Edit…` and `Writing…` labels go, because the board and the ticket ask for minimal movement.
- Epic Chat: `Autopilot is replying`.
- `CodingTurnStatus.elapsedText` gives `0:14`, `1:05` and `1:02:05`. Both chats use it, so `CodingStatusRow.plainText` is deleted.

### D9 [planner-decided, H3] The row layout takes an optional badge

`ToolCallRowLayout` requires exactly four subviews. It now treats the first three as mark, name and target, the last as the chevron, and anything between as fixed-width badges. The badge width comes off `available` before `ToolCardRowWidths.widths` runs, so that function and its test do not change.

### D10 [planner-decided, H3] Fixtures and screenshots

- `chat-2` becomes an `agy` chat. Its stream has five calls: `read_file` with range and result text, `read_file`, `batch_search` over MCP, `edit_file`, and a running `run_command`.
- `epic-2` streams three calls: two done, one running.
- New screenshot `coding-tool-detail`: the live group open with its first `read_file` row expanded. The test closes the group again before the queue step.
- `coding-thread-live` and `epic-chat-live` now show the collapsed live group. `coding-thread` shows the finished group.
- The total goes from 45 to 47 in `ci.yml` and `AGENTS.md`.

Modern web guidance does not apply: this is native SwiftUI.

## Reuse

Searched `origin/main` for `font(`, `attributedText`, `verbClass`, `groupOverrides`, `expandedTools`, `elapsedText`, `inputText`, `resultText`, `isPending`.

- `CodingToolGroups`, `CodingTurnStatus`, `CodingToolCall`, `CodingTurnEvent`, `LiveTurn`: extended.
- `ToolCallCard`, `ToolGroupCard`, `ToolCallRowLayout`, `CodingStatusRow`, `UserMessageBubble`, `MessageText`: extended in place; Coding and Epic Chat already share them.
- `ToolCardRowWidths`, `ToolStatusMark`, `PulseDot`, `MarkdownBlocks`: left as they are.
- `InlineMarkdownText`: merged into `MessageText` (D2).
- `RunRowView.elapsedText`: a different run-age text. Left as is.
- Conductor Web decodes the same `inputText` and `resultText` keys in `frontend/src/lib/inbox-chat.ts`. The iOS names match it.

## Risks / Trade-offs

- **R1** `swift` is not installed on the Linux host where this plan was written, and no eligible build host runs macOS -> the CI jobs `macos` and `ui-evidence` are the proof. Push early and read them.
- **R2** Real Antigravity `read_file` range keys were not seen in a captured stream -> `StartLine` and `EndLine` come from the ticket; the key match ignores case and `_`, and a missing range shows no badge.
- **R3** Parsing runs on each draw of an open group -> groups start collapsed, and the input is at most 500 characters.
- **R4** `ui-evidence` on `main` at `6003d7f` failed once in `testUnselectedTabsRepaintNavigationBarsAfterThemeSwitch`, in Simulator automation -> the test is not part of this change. Re-run the job when only that test fails, and say so in the pull request.
- **R5** The board copy must pass `repo-guards` -> a search for private addresses and host names in the board found none.
