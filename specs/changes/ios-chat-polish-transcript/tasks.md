# Tasks: ios-chat-polish-transcript

<!-- opsx:tdd-header:begin -->
## Test rule for this change

A test case (TC) in this file names a behaviour that must hold. It is not a request for a new test function.

1. Before you write a test, find the tests that already drive the same code. Extend one, or add a parametrize row.
2. Write a new test function only for a behaviour that no existing test fails on.
3. See each new test fail without your change. A test that passes before the change proves nothing.
4. Cover every TC: with a new test, with an extended test, or with a note under the task, `covered by <test name>`.
5. State two numbers in the pull request: new unit test functions and added source lines. Above 5 new tests and above 1 test for each 10 added source lines, state the reason.
6. A task on a Makefile, a prompt, a document, a preset or a migration gets no unit test. Its proof is the command in its Validation line, run and quoted in the pull request.

The `testing` context has the full rules. It wins over any other test instruction in this file.
<!-- opsx:tdd-header:end -->

<!-- opsx:repos-table:begin -->
## Repositories & Branches

| Repo | Path | Branch | Role |
|------|------|--------|------|
| `conductor-ios` | `the prepared workspace` | `feat/harn-5180-ios-chat-polish-transcript` | Code changes — ConductorCore tool data, transcript views, fixtures, screenshots, CI count and docs |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the inputText and resultText wire shape |
| `chat-engine-py` | `read-only sibling checkout` | `main` | Not involved — source of the tool event wire shape |
<!-- opsx:repos-table:end -->


Part 1 of 2 for HARN-5180. Read `design.md` first. Part 2 owns the composer, the pickers, the New Coding Chat form and the queued card: do not change them here.

Files (27): ConductorCore `Models/CodingChatModels.swift`, `Chat/CodingTurnStream.swift`, `Chat/CodingToolGroups.swift`, `Chat/CodingTurnStatus.swift`, new `Chat/CodingToolKind.swift`, `Chat/CodingToolDetail.swift`, `Chat/ToolDisclosure.swift`; tests `ModelDecodingTests`, `CodingTurnStreamTests`, `CodingToolGroupsTests`, new `CodingToolDetailTests`; app `App/Chat/` `ChatPrimitives`, `MessageText`, `ChatThreadView`, new `ChatTypography`; `App/Coding/` `MarkdownBlockView`, `CodingMessageRow`, `CodingStatusRow`, `ToolCallCard`, `CodingChatThreadView`; `App/Epic/` `EpicChatView`, `EpicActionCard`; `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`, `docs/design/ios-chat-polish-preview.html`.

`swift` may be missing on the build host. Then the CI job `macos` runs the unit tests, and its result is the proof (R1).

## 1. ConductorCore: tool data, summaries and details

<!-- opsx:phase-summary:1:begin -->
**Goal**: Put all tool text logic in the pure Swift package, where it is unit tested.
**Input**: origin/main; server wire facts in design Context
**Output**: Decoded tool text, CodingToolKind, CodingToolDetail, ToolDisclosure, new summary and status texts
**Validation**: swift test --package-path Packages/ConductorCore exits 0, locally or in the CI job macos
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Decode `inputText` and `resultText` on `CodingToolCall`, and `inputText`, `resultText` and `resultChars` on the live `tool` and `tool_result` events; merge them in `LiveTurn.apply` (D7).
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter "ModelDecodingTests|CodingTurnStreamTests"
  - **Expected Output**: Both classes pass
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: decode a stored tool part with inputText, resultText and resultChars 4812 → the tool call has the three values; with inputText as a number → nil and the part still decodes (extend testDerivesCodingToolInputSummaryFromCardAndInput)
    - TC2: apply a decoded live tool line with inputText, then its tool_result line with resultText and resultChars → the finished part has all three (extend testFoldsTextMergesToolResultAndDone)
    - TC3: apply a tool line without inputText, then a tool_result line with inputText → the finished part has the result's inputText
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `CodingToolKind`, and rewrite `CodingToolGroups.summary` to the count-first form with an `isRunning` argument (D3, D4). Replace the old summary expectations in `CodingToolGroupsTests`.
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests
  - **Expected Output**: The class passes with the new texts
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: summary of 5 calls with 1 unfinished, running → 5 steps · 4 done, 1 running; 4 finished calls, running → 4 steps · 4 done; 1 unfinished call → 1 step · 1 running
    - TC2: summary of finished calls [Read, read_file, view_file, mcp__conductor__batch_search] → 4 steps · 3 reads, 1 search
    - TC3: summary of [run_command, command_execution, Bash, file_change, edit_file, Edit] → 6 steps · 3 commands, 3 edits
    - TC4: summary of [Task, mcp_my_server_batch_search, WebFetch] → 3 steps · 1 search, 1 fetch, 1 other
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add `ToolDisclosure` with every group and tool closed at the start (D5).
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests
  - **Expected Output**: The disclosure case passes
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: a new ToolDisclosure asked about any group key → closed; after one toggle → open, and another group and a tool with the same key stay closed; after a second toggle → closed
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Add `CodingToolDetail`: field reading for whole and cut JSON, line range, target, rows and preview (D6).
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolDetailTests
  - **Expected Output**: The new class passes
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: read_file with inputText {"Path":"/w/App/A.swift","StartLine":1,"EndLine":172} and resultChars 4812 → target A.swift, badge L1–172, rows Path /w/App/A.swift, Range Lines 1–172, Result 4,812 chars
    - TC2: the same range from {"AbsolutePath":…,"StartLine":40} → badge L40+; from Read {"file_path":…,"offset":10,"limit":20} → L10–29; with no range keys, or an end before the start → no badge and no Range row
    - TC3: edit_file whose JSON inputText is cut with … inside a later value → Path is still read and the cut value is not shown
    - TC4: run_command with a raw command inputText, unfinished → target is the command, rows Cmd and Status Running…; command_execution finished with an error → Status Failed
    - TC5: Grep with pattern and path → target "p in src", row Query "p (path: src)"; batch_search with three queries → target is the first query and +2
    - TC6: file_change with two changes → target is the first file name and +1, Path lists both
    - TC7: resultText of three lines, not cut → Result adds 3 lines; cut resultText → no line count; resultChars 0 → No output
    - TC8: a tool with no inputText but a path → Path from the path field; an unknown tool with inputText → row Input with that text
<!-- opsx:tdd:1.4:end -->
- [x] 1.5 Change `CodingTurnStatus.label` and `elapsedText` to the calm status line texts (D8).
<!-- opsx:tdd:1.5:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests
  - **Expected Output**: testTurnStatusLabelsAndFormatsElapsedText passes with the new values
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: label for a live turn with 0, 1 and 5 tool calls, and for no live turn → Working, Working · 1 tool call, Working · 5 tool calls, Working
    - TC2: elapsedText of -3, 14, 65 and 3725 seconds → 0:00, 0:14, 1:05, 1:02:05
<!-- opsx:tdd:1.5:end -->

## 2. App: transcript views

<!-- opsx:phase-summary:2:begin -->
**Goal**: Draw the board transcript in all three chats with one type scale.
**Input**: Phase 1 types
**Output**: Transcript views that match the board, with no fade and no auto-opening group
**Validation**: The CI job macos builds the app; git grep finds no groupOverrides, isPending: or InlineMarkdownText under App/
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `ChatTypography.swift` and apply it to `MessageText`, `MarkdownBlockView` and `UserMessageBubble`; merge `InlineMarkdownText` into `MessageText`; style inline code (D1, D2).
- [x] 2.2 Remove `isPending` and its 60% fade from `UserMessageBubble` and its three callers; set the bubble radius and padding (Visual Delta).
- [x] 2.3 Rebuild `ToolCallCard` and `ToolGroupCard` on `CodingToolDetail` and the new summary: two-colour header, range badge, detail box, bounded preview, explicit accessibility labels with the summary text and an expanded or collapsed value (D4, D6, D9).
- [x] 2.4 Use `ToolDisclosure` in `CodingMessageRow`, `CodingChatThreadView` and `EpicChatView`; delete `groupOverrides`, `expandedTools` and the copied toggle functions (D5).
- [x] 2.5 Make `CodingStatusRow` one plain line with the elapsed time at the right edge (D8).
- [x] 2.6 Apply the scale to the rest of the transcript: history dividers, compact marker, speaker header, notices, past-session banner, context pills, brief count, `EpicActionCard`, and the Conductor Chat captions. The Epic title becomes 16 pt, as on the board. Leave the composers and queued cards for Part 2 (D1).

## 3. Evidence

<!-- opsx:phase-summary:3:begin -->
**Goal**: Prove the result in light and dark against the approved board.
**Input**: Phases 1 and 2
**Output**: 47 screenshots, the board in the repo, and UI evidence in the pull request
**Validation**: CI jobs macos, ui-evidence and repo-guards are green on the pull request head
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Copy the board unchanged from commit `d2fd3396c721f2aba1f99a9a6e6791d03fa8875e` to `docs/design/ios-chat-polish-preview.html`, and add it to the approved boards in `AGENTS.md`.
- [x] 3.2 Update `UIFixtures` and `ScreenshotTests` for the new texts, add the `coding-tool-detail` screenshot in both themes, and raise the count from 45 to 47 in `ci.yml` and `AGENTS.md` (D10).
- [ ] 3.3 Push, then check that the CI jobs `macos`, `ui-evidence` and `repo-guards` are green on the pull request head (R1, R4).
- [ ] 3.4 Download the `ios-simulator-screenshots` artifact. Compare `coding-thread`, `coding-thread-live`, `coding-tool-detail` and `epic-chat-live`, in light and dark, with the board's transcript regions. Fix each mismatch or state it as a kept difference. Write `## UI evidence` in the pull request body with the board path, the kept differences of D2 and D6, and the regions left to Part 2.

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-30
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 5 task(s)
- 18 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
