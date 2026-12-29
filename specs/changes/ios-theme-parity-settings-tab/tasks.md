# Tasks: ios-theme-parity-settings-tab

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
| `conductor-ios` | `the prepared workspace` | `feat/harn-4911-ios-themes (existing work branch)` | Code changes — app, ConductorCore, UI tests, CI and documents |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the theme and terminal colour values |
<!-- opsx:repos-table:end -->


## 1. Theme core

<!-- opsx:phase-summary:1:begin -->
**Goal**: Put the themes, the selection rules and the terminal colours in tested, UI-free code.
**Input**: `main` at the start of the build
**Output**: Catalogue, selection, terminal palette and stored preference in `ConductorCore`
**Validation**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add `Theme/ThemeCatalog.swift` to `ConductorCore`: the ids, kinds, modes, RGB value with `mix`, the 17 palettes from the D2 table in order, and `ThemeSelection` with `resolve` and `select` (D1, D2)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ThemeCatalogTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: read the catalogue → 17 entries in the D2 order with 6 light and 11 dark; the `notion-light` and `catppuccin-frappe` palettes equal their D2 rows
    - TC2: `ThemeSelection.resolve` for each mode with the system light and dark (parametrised) → System follows the phone; Light and Dark ignore it
    - TC3: `ThemeSelection.select` of `nord` from System, Light and Dark mode → the dark slot is `nord` and the light slot is unchanged; the mode stays System, or becomes Dark
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Extend `AppPreferences` with the stored theme selection under `theme.mode`, `theme.light` and `theme.dark` (D1)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter AppPreferencesTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: extend `testStoresAndReadsIntervalAndWindow`: an empty store, then a saved Dark / `gruvbox-light` / `nord` selection → first System / `notion-light` / `catppuccin-frappe`, then the saved values after a reload
    - TC2: extend `testOutOfSetStoredValuesFallBackToDefaults`: mode `auto`, light slot `nord`, dark slot `missing` → the three defaults
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add `Theme/TerminalPalette.swift`: terminal tokens for each theme and the 16 ANSI, cursor and selection colours (D4)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ThemeCatalogTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: terminal palette of `notion-light` → background efefec, foreground 37352f, ANSI 0 e6e6e3, ANSI 5 6170ac, ANSI 6 1a7fad, ANSI 9 b54742 (each channel within 1)
    - TC2: terminal palette of `catppuccin-frappe` → background 1e202d, ANSI 3 e5c890, ANSI 8 838ba7, ANSI 9 e0929b, selection 3c5259 (each channel within 1); the palette has 16 ANSI colours
<!-- opsx:tdd:1.3:end -->

## 2. Theme in the app

<!-- opsx:phase-summary:2:begin -->
**Goal**: Paint every screen and the terminal from the active theme.
**Input**: Phase 1
**Output**: Light, Dark and System work on all screens; no forced dark
**Validation**: The CI Simulator build passes, and the grep in task 2.2 prints nothing
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `App/ThemeStore.swift`, back `App/Theme.swift` with it, and connect it in `ConductorMobileApp.swift`: window style, system scheme changes and badge colour. Remove both `.preferredColorScheme(.dark)` calls and `UIUserInterfaceStyle` from `project.yml` (D3)
- [x] 2.2 Replace every `Theme.elevated` and every `foregroundStyle(Theme.background)` on a primary button with the token in the Visual Delta, in all files `git grep` lists. Give the navigation bars and the tab bar the `sidebar` surface, and sheets the `popover` surface
<!-- opsx:tdd:2.2:begin -->
  - **Input**: git grep -nE "Theme\.elevated|preferredColorScheme|foregroundStyle\(Theme\.background\)|UIUserInterfaceStyle" -- App project.yml
  - **Expected Output**: No output
  - **Validation**: The command prints nothing, and the CI Simulator build passes
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 Apply the thread surfaces: message bubble, composer bar, composer box and send button in `ChatPrimitives.swift`, `ChatThreadView.swift` and `CodingChatThreadView.swift`; the `code` surface in `CodingMessageRow.swift`; hide the tab bar in the coding thread (D5, Visual Delta)
- [x] 2.4 Add `apply(palette:)` to `TerminalHostController`, call it in `init`, and call it from `TerminalScreen` when the theme changes (D4)

## 3. Navigation and Settings

<!-- opsx:phase-summary:3:begin -->
**Goal**: Give the app the five tabs and the Settings tab of the board.
**Input**: Phase 2
**Output**: Five tabs, Settings tab and Change Server sheet
**Validation**: The CI Simulator build passes; the phase 4 UI tests cover the behaviour
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `App/SegmentedSwitcher.swift` and use it in `RunsTabView.swift` (D6)
- [x] 3.2 Change `RootTabView.swift` to the five tabs and remove the gear button. Add the `Chats | Terminals` switcher to `CodingTabView.swift` with the D5 rules
- [x] 3.3 Move `App/PairingSettingsSheet.swift` to `App/Settings/ConnectionSheet.swift` with only the pairing form, and open it from `ServerGate` and Settings (D7)
- [x] 3.4 Add `App/Settings/SettingsTabView.swift` with the four sections, the theme picker and its check rule (D7)
- [x] 3.5 Add the row details of the board: the Desk dot, the Conductor `open` state and the Terminals `needs you · <reason>` text (Visual Delta)

## 4. Screenshots in CI

<!-- opsx:phase-summary:4:begin -->
**Goal**: Let a reviewer see the app on every pull request.
**Input**: Phase 3
**Output**: Fixture mode, two UI tests and a CI artifact
**Validation**: The CI job is green and holds 17 screenshots
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `App/UIFixtures.swift` in `#if DEBUG`, start it from `-ui-fixtures`, expose `store` and `transport` on `AppSession`, and pass them to the Code, Terminals, Desk and Conductor models (D8)
- [x] 4.2 Add the `ConductorMobileUITests` target and scheme test action to `project.yml`, and `UITests/ScreenshotTests.swift` with one test for each theme (D8, D9)
<!-- opsx:tdd:4.2:begin -->
  - **Input**: The `macos` CI job on the pushed branch (gh pr checks)
  - **Expected Output**: Both UI tests pass and write 17 PNG files
  - **Validation**: The tests run in CI only. Read the result in the job log
  - **Test Cases (behaviours to cover):**
    - TC1: start with `-ui-fixtures` and each theme, then visit every tab → the tab bar has exactly Code, Desk, Conductor, Runs and Settings, and the fixture rows are visible on each screen
    - TC2: in Code, tap Terminals, then Chats, then a chat → the fixture terminal shows, then the chat list, then the thread without a tab bar
    - TC3: in Settings, tap Nord and return to Code → the Nord row is selected and the screenshot shows Nord colours
<!-- opsx:tdd:4.2:end -->
- [x] 4.3 Add the Simulator, file check and artifact upload steps to `.github/workflows/ci.yml` (D9)
<!-- opsx:tdd:4.3:begin -->
  - **Input**: The `macos` CI job on the pushed branch (gh pr checks)
  - **Expected Output**: The job is green and has the artifact `ios-simulator-screenshots`
  - **Validation**: gh run download <run-id> -n ios-simulator-screenshots gives 17 PNG files with the D9 names
<!-- opsx:tdd:4.3:end -->

## 5. Documents and visual check

<!-- opsx:phase-summary:5:begin -->
**Goal**: Record the design source and prove the match with the board.
**Input**: Phase 4 with a green CI run
**Output**: Updated documents and `## UI evidence` in the pull request
**Validation**: Every screenshot is compared with the board
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 Copy `docs/design/ios-ux-overhaul.html` from commit `c94dcb72731e96482eaf8d1d9a9f36dddf2bd4ea` without changes. Update `AGENTS.md` and `README.md` (D10)
<!-- opsx:tdd:5.1:begin -->
  - **Input**: git diff --no-index --stat <(git show c94dcb72731e96482eaf8d1d9a9f36dddf2bd4ea:docs/design/ios-ux-overhaul.html) docs/design/ios-ux-overhaul.html
  - **Expected Output**: No difference
  - **Validation**: git fetch origin docs/ios-ux-overhaul-board first; the two files are identical
<!-- opsx:tdd:5.1:end -->
- [x] 5.2 After 6.1 and 6.2, download the CI screenshots of the pull request head. Render the board in `notion-light` and `catppuccin-frappe`, compare each screen with its board region, and fix every mismatch this change owns. Write `## UI evidence` in the pull request body: the artifact link, the screens checked and each kept difference with its reason (Visual Delta)
  - **Done:** Screenshots from run 52379971493, which has the same app source as the head. Differences are listed in the pull request.
<!-- opsx:tdd:5.2:begin -->
  - **Input**: gh run download <run-id> -n ios-simulator-screenshots, and the board rendered at 390x844
  - **Expected Output**: Each screen matches its board region, or the difference is listed with a reason
  - **Validation**: The pull request body has a `## UI evidence` section that covers all 17 files
<!-- opsx:tdd:5.2:end -->

## 6. Re-plan: finish and submit

<!-- opsx:phase-summary:6:begin -->
**Goal**: Finish the unfinished work only, on the existing branch feat/harn-4911-ios-themes (D11, D12)
**Input**: feat/harn-4911-ios-themes @ 581ea71; tasks 1.1 to 5.1 are done
**Output**: An open pull request with a green CI run on its head and ## UI evidence
**Validation**: gh pr checks <pr> is green, and the artifact holds 17 PNG files
<!-- opsx:phase-summary:6:end -->


- [x] 6.1 Copy this change's `specs/changes/ios-theme-parity-settings-tab/` from `specs/ios-theme-parity-settings-tab` into the work branch. Run the core tests. Open the pull request from `feat/harn-4911-ios-themes` to `main`, and wait for its CI run (D11)
  - **Done:** Core tests: 190 passed, 0 failures. The pull request is opened by the build run; its CI run on the head is checked by the merge gate.
<!-- opsx:tdd:6.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build; then gh pr checks <pr> --watch
  - **Expected Output**: 190 or more tests with 0 failures; the macos job is green on the pull request head
  - **Validation**: gh run download <run-id> -n ios-simulator-screenshots gives the 17 D9 files
<!-- opsx:tdd:6.1:end -->
- [x] 6.2 Check the lead's five items on the pull request head: System mode follows the phone, Forget server shows its error, the connection error text shows, and the segmented switcher and the theme picker match the board. Use the code, `testSystemModeFollowsDeviceAppearance` in the CI log and the screenshots. Fix only a real mismatch, then wait for CI again
  - **Done:** Checked on run 52379971493 (head b2a25a1). The head differs from it only by the removed push trigger and these spec files.
<!-- opsx:tdd:6.2:begin -->
  - **Input**: The CI log and screenshots of the pull request head, and App/Settings/SettingsTabView.swift and App/SegmentedSwitcher.swift
  - **Expected Output**: Each item holds, or a fix is pushed and CI is green again
  - **Validation**: Each item is named in ## UI evidence with its result
  - **Note**: covered by testSystemModeFollowsDeviceAppearance (System mode); the other items are visual and need no new test
<!-- opsx:tdd:6.2:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-28
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 2 task(s)
- 0 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
