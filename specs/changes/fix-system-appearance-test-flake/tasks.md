# Tasks: fix the flaky System appearance UI test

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
| `conductor-ios` | `workspace root` | `fix/harn-5096-system-appearance-flake` | Code changes — UI test and debug-only window-trait value (already pushed at 218af57); PR verification left |
<!-- opsx:repos-table:end -->


## 1. Find the losing layer

<!-- opsx:phase-summary:1:begin -->
**Goal**: Learn which layer loses the dark-to-light change.
**Input**: origin/main and the case table in design.md D2.
**Output**: Done: case B, run 52532181043 (720 switches, 1 failure).
**Validation**: Each failing switch is matched to one case by its time in the probe log.
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add the temporary probe and the temporary six-switch UI test with its recovery steps, on the build branch only (D1, R1)
- [x] 1.2 Temporarily change the `ui-evidence` job in `.github/workflows/ci.yml` to run only that test with `-test-iterations 30`, print the probe log even when the test fails, and allow 60 minutes. Push, and wait for the job to end before the next push (D1, R3, R5)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: The temporary ui-evidence job: `xcodebuild test ... -only-testing:ConductorMobileUITests/ScreenshotTests/<temporary test> -test-iterations 30`, then `xcrun simctl spawn "$DEVICE_ID" log show --predicate 'subsystem == "appearance-probe"'`
  - **Expected Output**: 180 switch results, and a probe line about once a second with the scene, window, colorScheme and store values
  - **Validation**: The job log holds both outputs. A red job is acceptable in this phase
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Match each failing switch to a case in the D2 table by its time in the probe log. If there is none, run the second batch as in D3 and R2. Record the run links, the number of switches, the number of failures and the case for the PR body

## 2. Fix it

<!-- opsx:phase-summary:2:begin -->
**Goal**: Fix the measured layer without weakening the check.
**Input**: Case B from phase 1.
**Output**: Done: gated recovery at both selection checks and a failure message that names device and window appearance.
**Validation**: Both CI jobs build, and phase 3 passes.
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Apply the fix for the measured case and no other: `UITests/ScreenshotTests.swift` for A, B or F, `App/RootTabView.swift` for C, `App/Settings/SettingsTabView.swift` for D, the slow repaint code for E. For B, add the gated window-trait value first (D2, D3)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: The case recorded in 1.3
  - **Expected Output**: The matching D2 fix only, with the final selection check and its 10-second limit unchanged
  - **Validation**: Task 3.1 passes all 60 iterations
  - **Test Cases (behaviours to cover):**
    - TC1: app in System mode on a dark phone, then the phone switches to light -> Notion Light is selected within 10 seconds; covered by testSystemModeFollowsDeviceAppearance
    - TC2: app in System mode, phone reports light but the app keeps the dark theme -> the test fails; no recovery step hides it. Check by review of the gate, not by a new test
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add the device appearance to the failure message of the selection check in this test. Keep the check and its 10-second limit (D4)

## 3. Prove it and clean up

<!-- opsx:phase-summary:3:begin -->
**Goal**: Show that the test is reliable, leave no temporary code, and verify on a pull request.
**Input**: Branch fix/harn-5096-system-appearance-flake at 218af57 (60/60 on c0f0e8c, cleanup done).
**Output**: One PR with green macos and ui-evidence checks, 31 screenshots and a PR body with the measured evidence.
**Validation**: gh pr checks shows every check passed on the final head, and the screenshot artifact has 31 PNG files.
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Point the temporary job at `testSystemModeFollowsDeviceAppearance` with `-test-iterations 60`. If any iteration fails, go back to 1.3 with the new evidence (D5)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: `xcodebuild test ... -only-testing:ConductorMobileUITests/ScreenshotTests/testSystemModeFollowsDeviceAppearance -test-iterations 60`
  - **Expected Output**: 60 passed iterations, 0 failed
  - **Validation**: Count the passed and failed lines for this test in the job log
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Remove the probe, the temporary test and every `.github/workflows/ci.yml` edit (R4)
<!-- opsx:tdd:3.2:begin -->
  - **Input**: `git fetch origin && git diff origin/main...HEAD -- .github/workflows/ci.yml` and `git grep -n appearance-probe -- App UITests .github`
  - **Expected Output**: Both print nothing
  - **Validation**: Quote both commands and their empty output in the PR body
<!-- opsx:tdd:3.2:end -->
- [ ] 3.3 Builder: check for a PR on `fix/harn-5096-system-appearance-flake`. Reuse it, or open one PR against `main` at head `218af57`. Push no new commit to start CI (D6)
- [ ] 3.4 Wait for the normal `pull_request` run. Both `macos` and `ui-evidence` must be green on the final head, with all UI tests passed and all 31 screenshots uploaded, Light (Notion Light) and Dark (Catppuccin Frappé) included. On a failure, follow D6 (D5, D6)
<!-- opsx:tdd:3.4:begin -->
  - **Input**: The normal pull_request CI run on the PR head
  - **Expected Output**: macos and ui-evidence passed; testSystemModeFollowsDeviceAppearance passed; ios-simulator-screenshots artifact with 31 PNG files, Light and Dark included
  - **Validation**: gh pr checks <pr> shows every check passed; list the artifact files
  - **Note**: Read the log before any push on failure (D6). Never loosen the selection assertion.
<!-- opsx:tdd:3.4:end -->
- [ ] 3.5 Write the PR body: cause (case B), the three measured runs with their heads and counts from the design.md table, what changed between `9a9f074` and `c0f0e8c`, the 3.2 empty-diff commands, the normal run link and `## UI evidence` (D6)

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 1 task(s)
- 0 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
