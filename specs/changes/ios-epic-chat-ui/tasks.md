# Tasks: ios-epic-chat-ui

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
| `conductor-ios` | `the prepared workspace` | `feat/harn-5015-ios-epic-chat-ui` | Code changes — epic chat screens, entry points, four small core changes, screenshots |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the wire shapes and web text, read only |
<!-- opsx:repos-table:end -->


Read `specs/changes/ios-epic-chat-core/design.md` ("Part 2 design") and open `docs/design/ios-epic-chat.html`
in both themes before phase 3.

Files (30, tests included). New in `App/Epic/`: `EpicChatModel.swift`, `EpicChatView.swift`,
`EpicComposer.swift`, `EpicActionCard.swift`, `EpicBriefSheet.swift`, `EpicSessionsSheet.swift`,
`EpicChatsModel.swift`. Changed in `App/`: `SegmentedSwitcher.swift`, `Chips.swift`, `UIFixtures.swift`,
`Chat/ChatPrimitives.swift`, `Coding/QueuedMessageCard.swift`, `Coding/CodingStatusRow.swift`,
`Coding/ModelEffortSheet.swift`, `Coding/CodingChatThreadView.swift`, `Conductor/ConductorChatsView.swift`,
`Desk/DeskListView.swift`, `Desk/DeskModel.swift`, `Runs/ProjectDetailView.swift`, `Runs/RunsModels.swift`.
Core: `EpicChatCore.swift`, `EpicChatText.swift`, `EpicChatsListCore.swift`, `EpicBriefCore.swift` and the
tests `EpicChatCoreTests.swift`, `EpicChatTextTests.swift`, `EpicChatsListCoreTests.swift`. Other:
`UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`.

## 1. Core gaps

<!-- opsx:phase-summary:1:begin -->
**Goal**: Close the four small gaps in ConductorCore that the screens need
**Input**: origin/main with HARN-5003 merged; D3 to D6
**Output**: Core changes with tests
**Validation**: swift test on ConductorCore, or the macos CI job
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Make `EpicChatCore.loadPolicy()` public and drop old policy reads (D3).
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All epic chat core tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI step "Run ConductorCore tests".
  - **Test Cases (behaviours to cover):**
    - TC1: activate with a policy without a brief, then loadPolicy() answered with a brief, then requestMode(.autopilot) from Standard -> mode is autopilot, needsBrief is false and one PUT to the mode route is sent
    - TC2: loadPolicy() held open, requestMode(.autopilot) from Standard saved, then the held read answers standard -> mode stays autopilot
    - TC3: covered by testTC3RequestAutopilotWithoutBriefAndServerRefusalSetNeedsBrief (no brief still refuses, with no extra request)
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `status:` to `EpicChatText.projectLine` (D4) and add `EpicChatText.decisionRow` (D5).
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatTextTests'
  - **Expected Output**: All text tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI step "Run ConductorCore tests".
  - **Test Cases (behaviours to cover):**
    - TC1: projectLine with status in_progress and 4 running; in_progress and 10/10; planned and 14/15; empty status and 1/2 -> "in_progress · 4 running", "in_progress · 10/10 features done", "planned · 14/15 features done", "1/2 features done" (extend the existing projectLine assertions)
    - TC2: decisionRow for row 5 with question "[HARN-4948] approval: Finish?" and decision "Finish as is"; with a question that has no key; with an empty rationale; with a two-line decision -> title "#D-5 · HARN-4948 Finish as is" over the rationale; title with no key; the question as summary; first line only (table of cases)
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Keep `repliedAt` and `hasOpenSession` across `EpicChatsListCore.load()` (D6), and add
      `EpicBriefCore.clearActionError()` (D9).
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatsListCoreTests'
  - **Expected Output**: All list tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI step "Run ConductorCore tests".
  - **Test Cases (behaviours to cover):**
    - TC1: load, loadReplyTime with an open session, then load again with the epic in the same mode -> the row still has repliedAt and hasOpenSession; load again with the epic paused -> both are cleared
<!-- opsx:tdd:1.3:end -->

## 2. Shared views

<!-- opsx:phase-summary:2:begin -->
**Goal**: Give the epic screens shared building blocks without changing other screens
**Input**: D13
**Output**: Extended views and two new shared pieces
**Validation**: macos CI build
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Extend the shared views in the D13 table. Keep every default, so no existing call changes. Move
      `ContextRing` to `App/Chat/ChatPrimitives.swift`.
<!-- opsx:tdd:2.1:begin -->
  - **Input**: macos CI job, then the ui-evidence screenshots
  - **Expected Output**: The app builds and the coding screens look as they do on main
  - **Validation**: No existing call site of the extended views changes. Task 6.4 compares the coding screenshots.
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add `SectionHeaderLabel` and `CompactButton` to `App/Chips.swift` (D13).

## 3. Epic chat screen

<!-- opsx:phase-summary:3:begin -->
**Goal**: Build the chat screen
**Input**: Phases 1 and 2; D2, D7 to D11
**Output**: Epic chat screen that runs on the part 1 cores
**Validation**: macos CI build, then phase 6
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `EpicChatRoute` and `EpicChatModel` (D2, D3): both cores, the poller, sheet actions, and the
      in-flight flags for mode and promote.
<!-- opsx:tdd:3.1:begin -->
  - **Input**: macos CI job, step "Build iOS simulator app"
  - **Expected Output**: The app builds
  - **Validation**: Read the code against D2, D3 and D9: one model, compare action ids only, sequence of policy reads, promote in-flight guard.
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `EpicActionCard` with the clamp measure, footer states and hand-off border (D9, D10).
- [x] 3.3 Add `EpicComposer`: model button, field, Send, Stop, and the locked form (D11).
- [x] 3.4 Add `EpicChatView`: navigation bar, mode strip with the alert, context pill, past banner, thread,
      notices, live row, queue and the one sheet slot (D7, D8, D10).
<!-- opsx:tdd:3.4:begin -->
  - **Input**: ui-evidence CI job
  - **Expected Output**: The epic-chat, epic-chat-live and epic-chat-past screenshots exist for both themes
  - **Validation**: The tests of 6.2 pass and 6.4 finds no unexplained mismatch.
<!-- opsx:tdd:3.4:end -->

## 4. Sheets

<!-- opsx:phase-summary:4:begin -->
**Goal**: Build the two sheets
**Input**: Phase 3; D5, D8, D9
**Output**: Brief & Log and Sessions sheets
**Validation**: macos CI build, then phase 6
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `EpicBriefSheet`: Policy tiles, brief, guardrails and the draft button; Decisions rows with
      the override and rule text forms (D5, D8, D9).
<!-- opsx:tdd:4.1:begin -->
  - **Input**: ui-evidence CI job
  - **Expected Output**: The epic-brief-policy and epic-brief-decisions screenshots exist for both themes
  - **Validation**: The tests of 6.2 pass and 6.4 finds no unexplained mismatch.
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Add `EpicSessionsSheet`: session cards, `Compact chat`, `Start fresh chat` (D8).

## 5. Entry points

<!-- opsx:phase-summary:5:begin -->
**Goal**: Open the chat from Conductor, Desk and Runs
**Input**: Phase 3; D4, D6, D12
**Output**: Three working entry points
**Validation**: macos CI build, then phase 6
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 Conductor tab: add `EpicChatsModel` and the three sections (D6, D12).
- [x] 5.2 Desk: add the Autopilot strip and the `N open` pill (D12).
- [x] 5.3 Runs: publish `epicOverviews` from `ProjectsModel`, load them beside the epics (first load and pull
      to refresh), and rebuild the open epic rows (D4, D12).
<!-- opsx:tdd:5.3:begin -->
  - **Input**: ui-evidence CI job
  - **Expected Output**: The project-epics screenshot exists for both themes
  - **Validation**: The tests of 6.2 pass and 6.4 finds no unexplained mismatch.
<!-- opsx:tdd:5.3:end -->

## 6. Evidence

<!-- opsx:phase-summary:6:begin -->
**Goal**: Prove each screen against the board in both themes
**Input**: Phases 1 to 5; D14
**Output**: 45 screenshots and the UI evidence section
**Validation**: macos and ui-evidence CI jobs are green on the final head
<!-- opsx:phase-summary:6:end -->


- [x] 6.1 Add the fixtures for both epics, the roadmap, the project epics, the Autopilot block, the
      autopilot options and the three chat kinds (D14). Use `CND` keys and no real host names.
- [x] 6.2 Add the two epic screenshot tests, with one check per entry point (D14).
<!-- opsx:tdd:6.2:begin -->
  - **Input**: xcodebuild test -only-testing:ConductorMobileUITests, in the ui-evidence CI job
  - **Expected Output**: All UI tests pass and 45 PNG files are written
  - **Validation**: Quote the "Screenshots written: 45 of 45" line in the pull request.
  - **Test Cases (behaviours to cover):**
    - TC1: launch with -ui-fixtures, open the Conductor tab and tap the idle epic -> the chat shows its reply, the answer card with Override and Promote, and no tab bar
    - TC2: in that chat tap Brief and log, then Decisions -> the policy tiles show, then the rows with an active pill
    - TC3: tap Override on the answer card -> the Decisions tab shows that row with the reason field, and Confirm Override is disabled while the field is blank
    - TC4: open Sessions and tap the closed session -> the past banner and Open active session show and the message field does not exist; Open active brings the field back
    - TC5: tap Open chat on the Desk strip -> the first epic of the block opens
    - TC6: open Runs, Projects, the project, then the running epic -> the live row, the queued card and Stop show
<!-- opsx:tdd:6.2:end -->
- [x] 6.3 Add the seven names to the screen list in `.github/workflows/ci.yml` and change 31 to 45 there and
      in both places in `AGENTS.md`. Name `App/Epic/` in no other document.
<!-- opsx:tdd:6.3:begin -->
  - **Input**: git grep -nE "\b31\b" -- AGENTS.md .github/workflows/ci.yml
  - **Expected Output**: No output
  - **Validation**: Exit status 1 from the command, and the ui-evidence job is green.
<!-- opsx:tdd:6.3:end -->
- [x] 6.4 Download the `ios-simulator-screenshots` artifact. Compare the 14 new files, `desk` and `conductor`
      with the same board view in `notion-light` and `catppuccin-frappe`. Check that `coding-thread`,
      `coding-thread-live`, `coding-thread-queued` and `coding-model-sheet` look as they do on `main`. Fix
      mismatches. Write `## UI evidence` in the pull request body, with the images and each kept difference.
<!-- opsx:tdd:6.4:begin -->
  - **Input**: The ios-simulator-screenshots artifact of the final head, and docs/design/ios-epic-chat.html
  - **Expected Output**: A "## UI evidence" section in the pull request body for both themes
  - **Validation**: Each board view has its screenshot beside it, and each remaining difference has a reason.
<!-- opsx:tdd:6.4:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 11 task(s)
- 12 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
