# Tasks: coding-chat-ui-overhaul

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
| `conductor-ios` | `the prepared workspace` | `feat/harn-4953-coding-chat-ui-overhaul` | Code changes — ConductorCore, app views, fixtures, UI tests, CI and AGENTS.md |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — server API unchanged |
<!-- opsx:repos-table:end -->


## 1. ConductorCore: Markdown blocks, tool groups, turn status

<!-- opsx:phase-summary:1:begin -->
**Goal**: Pure, tested logic for blocks, tool groups, status text, turn start time, draft mode and dictation removal
**Input**: design D1, D3, D5, D6, D7
**Output**: ConductorCore sources and unit tests
**Validation**: swift test --package-path Packages/ConductorCore exits 0
<!-- opsx:phase-summary:1:end -->


- [ ] 1.1 Extend `MarkdownBlocks.split` and `MarkdownBlock` in
      `Packages/ConductorCore/Sources/ConductorCore/Chat/MarkdownBlocks.swift` with headings, lists, quotes,
      pipe tables and rules, per design D1. Add `MarkdownListItem` and `MarkdownTableAlignment`. Keep the fence
      handling and the existing `.paragraph`/`.code` output unchanged. Extend `MarkdownBlocksTests.swift`.
      Validation: `swift test --package-path Packages/ConductorCore --filter MarkdownBlocksTests`.
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter MarkdownBlocksTests
  - **Expected Output**: All MarkdownBlocksTests pass, including the existing fence tests unchanged
  - **Validation**: Zero failures; the new cases fail on origin/main
  - **Test Cases (behaviours to cover):**
    - TC1: MarkdownBlocks.split("# Title\n### Sub ##\ntext") → [.heading(level:1,"Title"), .heading(level:3,"Sub"), .paragraph("text")]; "#nospace" and "####### seven" stay paragraphs
    - TC2: split("- a\n  - b\n- c") → one .list(ordered:false) with items level 0 "a", level 1 "b", level 0 "c"; split("1. one\n2) two") → .list(ordered:true) with numbers 1, 2; an indented non-marker line joins the previous item's text with a space; "- a\n1. b" → two list blocks
    - TC3: split("> q1\n> q2\nafter") → [.quote("q1\nq2"), .paragraph("after")]
    - TC4: split("| A | B |\n|:--|--:|\n| 1 | 2 \\| x |\n| 3 |") → .table(header ["A","B"], alignments [.leading,.trailing], rows [["1","2 | x"],["3",""]]); a header row without a delimiter row → .paragraph; pipes without outer bars parse the same
    - TC5: split("a\n\n---\n\n***") → [.paragraph("a"), .rule, .rule]; split("text\n---") → [.paragraph("text"), .rule]
    - TC6: a fenced block containing "# x", "- y" and "| a | b |" lines → one .code block with those lines verbatim (fences still win)
    - TC7: existing fence, CRLF, unclosed and empty-input behaviour: covered by testSplitsParagraphsAndBacktickCodeBlock, testSplitsTildeFenceAndUnclosedFenceToEnd, testSplitsEmptyAndPlainText
<!-- opsx:tdd:1.1:end -->
- [ ] 1.2 Add `Packages/ConductorCore/Sources/ConductorCore/Chat/CodingToolGroups.swift` with `CodingPartGroup`
      and `CodingToolGroups.group`, `summary` and `isRunning`, per design D3 (wording table included). Add
      `CodingToolGroupsTests.swift`.
      Validation: `swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests`.
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests
  - **Expected Output**: All CodingToolGroupsTests pass
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: CodingToolGroups.group([text, tool, tool, text, tool, compact]) → [.text(partIndex 0), .tools(2 tools, firstPartIndex 1), .text(partIndex 3), .tools(1 tool, firstPartIndex 4), .compact(partIndex 5)]; group([]) → []
    - TC2: summary of finished [Read, Read, Read, Bash] → "Read 3 files, ran 1 command"; [Edit] → "Edited 1 file"; [Grep, Glob, WebFetch] → "Searched 2 times, fetched 1 page"; [Task, Task] → "Used Task 2×"
    - TC3: summary of [Read finished, Edit unfinished with path "Tests/SnapshotTests.swift"] → "Editing SnapshotTests.swift · 2 steps"; single unfinished Bash with inputSummary "swift test" → "Running swift test"; unfinished unknown tool "Foo" with no path or input → "Running Foo"
    - TC4: isRunning → true when any tool is unfinished, false when all are finished
<!-- opsx:tdd:1.2:end -->
- [ ] 1.3 Add `Packages/ConductorCore/Sources/ConductorCore/Chat/CodingTurnStatus.swift` with `label(for:)` and
      `elapsedText(_:)`, per design D5. Add its cases to `CodingToolGroupsTests.swift` (one test file for the
      two small helpers).
      Validation: `swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests`.
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingToolGroupsTests
  - **Expected Output**: CodingTurnStatus cases pass
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: CodingTurnStatus.label(for:) with a live turn whose last part is an unfinished Edit tool → "Running Edit…"; last part text → "Writing…"; empty live turn or nil → "Working…"
    - TC2: elapsedText for [-3, 0, 8, 59, 60, 65, 3599, 3600, 3725] → ["0s","0s","8s","59s","1m 00s","1m 05s","59m 59s","1h 00m","1h 02m"]
<!-- opsx:tdd:1.3:end -->
- [ ] 1.4 Add `turnStartedAt` to `CodingChatThreadCore.State` and the injected `now` clock to
      `CodingChatThreadCore.init`; set it on `send` success and in `applyView`, per design D5. Extend
      `testSendPostsTurnOptionsShowsPendingUntilReloadAndHandlesConflict` and
      `testActivateFollowsActiveTurnThenReloadsStoredRows` in `CodingChatThreadCoreTests.swift`.
      Validation: `swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests`.
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: The two extended tests pass
  - **Validation**: Zero failures across CodingChatThreadCoreTests
  - **Test Cases (behaviours to cover):**
    - TC1: CodingChatThreadCore(now: fixed T) → send() succeeds → state.turnStartedAt == T (extend testSendPostsTurnOptionsShowsPendingUntilReloadAndHandlesConflict)
    - TC2: activate() on a view with active_turn started_at 2026-12-26T03:04:00Z → state.turnStartedAt equals that date; after the follow-up reload of an idle view → nil (extend testActivateFollowsActiveTurnThenReloadsStoredRows)
<!-- opsx:tdd:1.4:end -->
- [ ] 1.5 Make `CodingChatDraft.selectWorkspace` set the mode from the workspace (folder → plan, otherwise
      build), per design D6. Extend `testSelectHarnessFolderModeAndEffortDefault` in `CodingChatDraftTests.swift`.
      Validation: `swift test --package-path Packages/ConductorCore --filter CodingChatDraftTests`.
<!-- opsx:tdd:1.5:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatDraftTests
  - **Expected Output**: The extended test passes
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: draft.selectWorkspace(.folder(path:)) → request.mode == .plan; then selectWorkspace(.repository(id: "repo-1")) with worktree true → mode == .build and request.mode == .build (extend testSelectHarnessFolderModeAndEffortDefault)
<!-- opsx:tdd:1.5:end -->
- [ ] 1.6 Delete `Packages/ConductorCore/Sources/ConductorCore/Chat/DictationText.swift` and
      `Packages/ConductorCore/Tests/ConductorCoreTests/DictationTextTests.swift`, per design D7. This task lands
      in the same commit as task 2.5, which removes the last user (`SpeechDictation`).
      Validation: `swift test --package-path Packages/ConductorCore` passes and
      `git grep -n DictationText -- Packages App` prints nothing.

## 2. App: Coding Chat thread

<!-- opsx:phase-summary:2:begin -->
**Goal**: Render blocks and groups, show the status row, remove Plan/Build and dictation, add keyboard collapse
**Input**: Phase 1 APIs; design D2, D4, D5, D6, D7, D8
**Output**: App/Coding views and project.yml
**Validation**: CI unsigned Simulator build passes
<!-- opsx:phase-summary:2:end -->


- [ ] 2.1 Add `App/Coding/MarkdownBlockView.swift` that renders every `MarkdownBlock` case with `Theme.*` tokens,
      per design D2. Move the private `CodeBlockView` from `CodingMessageRow.swift` into it unchanged. Switch
      `CodingMessageRow.textBlocks` to the new view.
      Validation: the unsigned Simulator build in CI (`xcodegen generate && xcodebuild build -scheme
      ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`) passes.
- [ ] 2.2 Add `ToolGroupCard` to `App/Coding/ToolCallCard.swift` and an `isEmbedded` flag on `ToolCallCard`;
      render `CodingToolGroups.group(message.parts)` in `CodingMessageRow`, with the group key, the
      `groupOverrides` state in `CodingChatThreadView` and the expand rule, per design D3 and D4.
      Validation: the CI Simulator build passes.
- [ ] 2.3 Add `CodingStatusRow` (pulse dot, `CodingTurnStatus.label`, `TimelineView` timer from
      `state.turnStartedAt`) at the end of the transcript, shown while `hasTurnRunning`. Remove
      `showsWorkingLine` and the "Working…" line, per design D5.
      Validation: the CI Simulator build passes.
- [ ] 2.4 Remove the Plan/Build `modePicker` from `CodingChatThreadView`, `modeSection` (and its use at line 52)
      from `App/Coding/NewCodingChatSheet.swift`, and `selectMode` from `CodingChatThreadModel`, per design D6.
      Validation: the CI Simulator build passes and
      `git grep -n -E 'Text\("(Plan|Build)"\)|modePicker|modeSection' -- App` prints nothing.
- [ ] 2.5 Remove dictation: delete `App/Coding/SpeechDictation.swift`, every `dictation` reference and the mic
      button in `CodingChatThreadView`, and the two usage keys in `project.yml`, per design D7.
      Validation: the CI Simulator build passes and
      `git grep -n -E 'SpeechDictation|dictation|NSMicrophoneUsageDescription|NSSpeechRecognitionUsageDescription' -- App project.yml`
      prints nothing.
- [ ] 2.6 Add keyboard collapse to `CodingChatThreadView`: `@FocusState` on the composer at the call site,
      `.scrollDismissesKeyboard(.interactively)` and a simultaneous tap gesture on the transcript, and the
      "Hide keyboard" button in `controlsBar` shown only while focused, per design D8. Do not change
      `ComposerTextField`.
      Validation: the CI Simulator build passes; the UI test steps in task 3.2 pass.

## 3. Fixtures, snapshots and CI

<!-- opsx:phase-summary:3:begin -->
**Goal**: Fixture data and screenshots show the new thread, idle and live, in both themes
**Input**: design D9
**Output**: UIFixtures, ScreenshotTests, ci.yml, AGENTS.md
**Validation**: CI screenshot step prints 19 of 19 and passes
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Update `App/UIFixtures.swift`: rich `chat-1` assistant row (tool run + Markdown that keeps the
      sentence the UI test waits for), the `chat-2` running thread route, and a `lines(_:)` override on
      `FixtureTransport` that yields the fixture stream and stays open until cancelled, per design D9.
      Validation: the CI screenshot step writes `notion-light-coding-thread.png` and
      `notion-light-coding-thread-live.png`.
- [ ] 3.2 Update `UITests/ScreenshotTests.swift`: the Hide keyboard steps after `coding-thread`, then open
      "Review the release notes", wait for "Running Edit…" and capture `coding-thread-live`, per design D9.
      Validation: the CI "Run Simulator screenshot tests" step passes.
<!-- opsx:tdd:3.2:begin -->
  - **Input**: The CI job 'Run Simulator screenshot tests' on the PR (macos-15, iPhone 16, iOS 18)
  - **Expected Output**: testNotionLightScreens and testCatppuccinFrappeScreensAndNordSwitch pass and write both coding-thread-live PNG files
  - **Validation**: CI step exits 0
<!-- opsx:tdd:3.2:end -->
- [ ] 3.3 Add `coding-thread-live` to the screen list in `.github/workflows/ci.yml` and change "of 17" to
      "of 19"; change "17 named PNG files" to "19" in `AGENTS.md`.
      Validation: the CI screenshot step prints "Screenshots written: 19 of 19".

## 4. Render verification

<!-- opsx:phase-summary:4:begin -->
**Goal**: Compare rendered screens with the approved board
**Input**: CI ios-simulator-screenshots artifact; docs/design/ios-ux-overhaul.html
**Output**: ## UI evidence in the PR body
**Validation**: Section present and names the four PNG files
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 Download the PR's `ios-simulator-screenshots` artifact (`gh run download <run-id> -n
      ios-simulator-screenshots`), open `*-coding-thread.png` and `*-coding-thread-live.png` for both themes,
      and compare them against `docs/design/ios-ux-overhaul.html` `#screen-thread` and `#composer` (design
      Visual Delta). Fix mismatches. Write `## UI evidence` in the PR body: what matches, and the kept
      differences (group duration, label shimmer, regions not owned here).
      Validation: the PR body has a `## UI evidence` section that names each of the four PNG files.
<!-- opsx:tdd:4.1:begin -->
  - **Input**: gh run download <run-id> -n ios-simulator-screenshots; open notion-light-coding-thread.png, notion-light-coding-thread-live.png, catppuccin-frappe-coding-thread.png, catppuccin-frappe-coding-thread-live.png
  - **Expected Output**: Each screen shows the board's grouped tool card, rendered Markdown (heading, list, table, code box), live group, status row with timer and no Plan/Build or mic
  - **Validation**: PR body has ## UI evidence naming the four PNG files and the kept differences
<!-- opsx:tdd:4.1:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 7 task(s)
- 16 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
