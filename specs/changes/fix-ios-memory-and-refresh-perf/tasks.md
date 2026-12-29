# Tasks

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
| `conductor-ios` | `~/Code/conductor-ios` | `feat/harn-5010-memory-and-refresh-perf` | Code changes — ConductorCore and App |
| `agentic-conductor` | `~/Code/agentic-conductor` | `main` | Not involved — read only, for how the server uses the Peek size |
<!-- opsx:repos-table:end -->


## 1. ConductorCore: Peek size and transport teardown

<!-- opsx:phase-summary:1:begin -->
**Goal**: Bound the Peek size and stop leaking URL sessions, with unit tests.
**Input**: origin/main; Peek asks for 1000 x 1000 and the transport has no deinit.
**Output**: Peek limits on TerminalSize, new request sizes, a transport that invalidates its sessions.
**Validation**: swift test --package-path Packages/ConductorCore passes.
<!-- opsx:phase-summary:1:end -->


- [ ] 1.1 Add `peekLimit`, `herdrPeek` and `clampedForPeek` to `TerminalSize` in `Terminal/TerminalTarget.swift` (D1)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter TerminalInputTests
  - **Expected Output**: Exit 0; the new clamp test passes
  - **Validation**: The test fails to compile or fails before the change and passes after it
  - **Note**: Put the test beside the other terminal value tests in TerminalInputTests.swift.
  - **Test Cases (behaviours to cover):**
    - TC1: `TerminalSize.clampedForPeek` on 1000x1000, 300x50, 200x500, 240x120, 45x40 and 0x0 → 240x120, 240x50, 200x120, 240x120, 45x40 and 2x2 (one test, a list of cases)
<!-- opsx:tdd:1.1:end -->
- [ ] 1.2 In `TerminalWebSocketClient.connectNow()`, request 160 x 50 for a herdr Peek and 240 x 120 for any other Peek; remove `peekDimension` (D2)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter TerminalWebSocketClientTests
  - **Expected Output**: Exit 0 with the expected sizes changed from 1000 to the new values
  - **Validation**: The herdr case fails before the change (it reads 1000) and passes after it
  - **Note**: ClientHarness needs a `target` parameter with its current value as the default.
  - **Test Cases (behaviours to cover):**
    - TC1: start a Peek client → the request asks for cols and rows 160x50 with observe=1 for a herdr target, and 240x120 for a Conductor terminal and an external tmux target. Extend testPeekRequestsThousandByThousandAndIgnoresPhoneSizeChanges with a list of targets and rename it
    - TC2: reconnect in Peek and switch Fit to Peek → covered by testReconnectIfNeededFromWaitingConnectsImmediatelyKeepingObserveValue and testSwitchFitToPeekSendsModeBeforeClosingAndReconnectsObserve, with 1000 changed to 240 and 120
<!-- opsx:tdd:1.2:end -->
- [ ] 1.3 Add a `deinit` to `URLSessionTransport` that calls `finishTasksAndInvalidate()` on both sessions, and make the two delegate properties internal (D3)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter URLSessionTransportTests
  - **Expected Output**: Exit 0 on macOS
  - **Validation**: TC1 fails on macOS without the deinit. On Linux it may pass either way, so the macos CI job is the proof
  - **Test Cases (behaviours to cover):**
    - TC1: send one request, then release the only reference to the transport → weak references to both session delegates become nil within 2 seconds
    - TC2 (macOS): call `lines(_:)`, release the transport after the first line, read on → all 50 lines arrive. Extend testLinesDeliversFirstNDJSONLineBeforeStreamEnds
<!-- opsx:tdd:1.3:end -->
- [ ] 1.4 Remove the default `transport` argument from `ConductorAPIClient.init` (D4)

## 2. App: terminal memory and shared transport

<!-- opsx:phase-summary:2:begin -->
**Goal**: Use the limits in the terminal view and share one transport.
**Input**: Phase 1 is done.
**Output**: A bounded Peek frame, 2,000 lines of scrollback, one URLSessionTransport per app session.
**Validation**: The grep in 2.3 shows one hit; the simulator build passes in CI.
<!-- opsx:phase-summary:2:end -->


- [ ] 2.1 In `App/Terminals/TerminalHostView.swift`, store `paneSize.clampedForPeek` in `hydrate` and set the scrollback to 2000 (D1, D8)
- [ ] 2.2 In `App/Terminals/TerminalScreenModel.swift`, pass the given `transport` to the `ConductorAPIClient` in the request builder (D4)
- [ ] 2.3 Remove the `= URLSessionTransport()` default from every initialiser in `App/` except `AppSession.init` (D4)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: git grep -n 'URLSessionTransport()' -- App Packages/ConductorCore/Sources
  - **Expected Output**: One line: the default argument of AppSession.init in App/AppSession.swift
  - **Validation**: Exactly one hit, and the CI simulator build passes
<!-- opsx:tdd:2.3:end -->

## 3. App: streaming, polling and bar styling

<!-- opsx:phase-summary:3:begin -->
**Goal**: Remove the repeated work on streamed deltas, polls and badge ticks.
**Input**: Phase 2 is done.
**Output**: Finished rows skip updates, one poll loop follows the setting, badge ticks do not walk the view tree.
**Validation**: The simulator build passes in CI; review against D5, D6 and D7.
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Make `CodingMessageRow` `Equatable`, make `isLive` a `let` without a default, and apply `.equatable()` to the row in `CodingChatThreadView.storedRow(index:)` only (D5)
- [ ] 3.2 Remove the poll task and `scenePhase` from `SessionInboxView`, run the `CodingTabView` poll loop on both sides, and correct its comment (D6)
- [ ] 3.3 Add `refreshBadgeAppearance()` to `ThemeStore` and call it from the two badge `onChange` handlers in `RootTabView` (D7)

## 4. Verification

<!-- opsx:phase-summary:4:begin -->
**Goal**: Prove the tests, the build and the unchanged look.
**Input**: Phases 1 to 3 are pushed on the PR branch.
**Output**: Green CI and a UI evidence section in the PR.
**Validation**: macos and ui-evidence pass; the screenshots match main.
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 Run the ConductorCore tests, push, and confirm that the `macos` and `ui-evidence` CI jobs pass on the PR
<!-- opsx:tdd:4.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore; gh pr checks
  - **Expected Output**: Zero failed tests; macos and ui-evidence are green
  - **Validation**: Quote both results in the PR body. Without a local Swift toolchain, use the macos job's test step
<!-- opsx:tdd:4.1:end -->
- [ ] 4.2 Download the `ios-simulator-screenshots` artifact, compare every screen with the artifact of the latest `main` run, fix any difference in look, and write `## UI evidence` in the PR body (D9)
<!-- opsx:tdd:4.2:begin -->
  - **Input**: gh run download <run-id> -n ios-simulator-screenshots, once for the PR run and once for the latest main run
  - **Expected Output**: The same set of PNG files with the same look; only times and ages may differ
  - **Validation**: Check the Code and Desk badge colour, the bar colours, code-terminals and coding-thread-live in both themes; list the result under ## UI evidence
<!-- opsx:tdd:4.2:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 6 task(s)
- 5 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
