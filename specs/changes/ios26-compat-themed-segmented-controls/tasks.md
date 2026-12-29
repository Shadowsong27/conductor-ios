# Tasks: ios26-compat-themed-segmented-controls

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
| `conductor-ios` | `the prepared workspace` | `the build branch for HARN-5000` | Code changes — project.yml, CI, SegmentedSwitcher, TerminalScreen, ModelEffortSheet, screenshot UI test, AGENTS.md |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — theme token source only; no change |
<!-- opsx:repos-table:end -->


## 1. iOS 26 compatibility opt-out

<!-- opsx:phase-summary:1:begin -->
**Goal**: Ship UIDesignRequiresCompatibility=true and make CI fail if the generated Info.plist lacks it.
**Input**: origin/main with project.yml info properties at lines 40-53
**Output**: project.yml carries the key; the macos CI job asserts it in the generated App/Info.plist
**Validation**: macos CI job green on the pull request, with the new PlistBuddy step passing
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add `UIDesignRequiresCompatibility: true` under `targets.ConductorMobile.info.properties` in `project.yml` (D1)
- [x] 1.2 Add the PlistBuddy step after `Generate Xcode project` in the `macos` job of `.github/workflows/ci.yml`, failing with a clear error when the value is not `true` (D2)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: Pull request CI run, macos job, step after 'Generate Xcode project'
  - **Expected Output**: PlistBuddy prints true and the step exits 0
  - **Validation**: macos job green; the step fails with the ::error:: line when the key is removed from project.yml (check locally by reading the script logic, not by pushing a broken commit)
  - **Note**: Copy the PlistBuddy pattern at ci.yml:182-183.
<!-- opsx:tdd:1.2:end -->

## 2. Themed segmented controls

<!-- opsx:phase-summary:2:begin -->
**Goal**: Remove the last two raw segmented pickers and use the themed SegmentedSwitcher.
**Input**: Phase 1 done; SegmentedSwitcher at its current API
**Output**: SegmentedSwitcher with size and horizontalInset; Peek/Fit and Effort use it; no .pickerStyle(.segmented) left in App/
**Validation**: git grep -n 'pickerStyle(.segmented)' -- App prints nothing; docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build exits 0; macos CI simulator build green
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `size` (`regular` / `compact`) and `horizontalInset` to `App/SegmentedSwitcher.swift`, with defaults that keep the current look (D3)
- [x] 2.2 Replace the Peek/Fit `Picker` in `App/Terminals/TerminalScreen.swift` with a compact `SegmentedSwitcher`, keeping the `Terminal mode` label and the `model.setMode` binding (D4)
- [x] 2.3 Replace the Effort `Picker` in `App/Coding/ModelEffortSheet.swift` with `SegmentedSwitcher` at zero horizontal inset (D5)

## 3. Screenshot evidence

<!-- opsx:phase-summary:3:begin -->
**Goal**: Render both changed screens in Light and Dark in CI and compare them with the board.
**Input**: Phase 2 done
**Output**: terminal-screen capture added; 31 PNGs in the ios-simulator-screenshots artifact; ## UI evidence in the pull request body
**Validation**: ui-evidence CI job green with 'Screenshots written: 31 of 31'
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add the `terminal-screen` capture to `UITests/ScreenshotTests.swift`, add it to the `ui-evidence` screen list, change `of 29` to `of 31` in `ci.yml`, and change 29 to 31 in `AGENTS.md` (D6, R1)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: ui-evidence CI job on the pull request (xcodebuild test -only-testing:ConductorMobileUITests on iPhone 16, iOS 18)
  - **Expected Output**: notion-light-terminal-screen.png and catppuccin-frappe-terminal-screen.png written; log prints 'Screenshots written: 31 of 31'
  - **Validation**: ui-evidence job green; the artifact holds 31 PNGs
  - **Test Cases (behaviours to cover):**
    - TC1: ScreenshotTests, open Terminals → 'Attach' on 'hexline-delivery' → the 'Terminal mode' element, the 'Peek' and 'Fit' buttons and the 'tmux' badge exist, and '<theme>-terminal-screen.png' is written for both themes; the test then returns to the Chats flow and the later captures still pass
<!-- opsx:tdd:3.1:end -->
- [ ] 3.2 Render and compare: open the pull request's `ios-simulator-screenshots` artifact. Compare `coding-model-sheet` and `terminal-screen` in both themes with the board (`ios-ux-overhaul.html` `.seg`, Model & Effort sheet) and the Visual Delta. Check that the tab bar in `code-chats` is unchanged. Fix mismatches (R2), and write `## UI evidence` in the pull request body
<!-- opsx:tdd:3.2:begin -->
  - **Input**: gh run download <run-id> -n ios-simulator-screenshots on the pull request head
  - **Expected Output**: Effort switcher has a background track, 1 pt border and card-coloured active segment, flush with the model cards; Peek/Fit toggle is themed and does not overlap SourceBadge or the menu; tab bar matches main
  - **Validation**: Each kept difference is stated in ## UI evidence in the pull request body
<!-- opsx:tdd:3.2:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 3 task(s)
- 1 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
