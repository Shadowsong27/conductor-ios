# Design: fix the flaky System appearance UI test

First planned at `origin/main @ 53ee6bf`. Re-planned at `origin/main @ 5815641`.

## Re-plan (2026-12-29): where the work stands

The lead asked for a re-plan: "Resume at the current CI step. Check logs first. No duplicate pushes. Verify the fix and 60 passes. Then require light and dark evidence and review." The inbox answer (gate b8a62056) adds: "Document both 60-run results and verify what changed between them." This section answers each point. I checked every fact below with `gh run view` and `git diff`.

**Branch state.** `fix/harn-5096-system-appearance-flake` is at `218af57`, and `origin/main @ 5815641` is an ancestor of it. Against main it changes only `App/RootTabView.swift` (+59) and `UITests/ScreenshotTests.swift` (+85, -4), plus this change directory. `git diff origin/main...218af57 -- .github/workflows/ci.yml` is empty. No pull request exists for the branch (`gh pr list --head ... --state all` is empty).

**Measured runs.** All three are push runs of the temporary job. Each is red only because that job writes no screenshots.

| Run | Head | What ran | Result |
|---|---|---|---|
| 52532181043 | `73059dd` (probe) | six-switch probe test, 30 iterations | 720 switches, 1 real failure: case B (device dark, window stayed light). Opposite-then-target recovery fixed it |
| 52542354900 | `9a9f074` (first fix) | real test, 60 iterations | `Executed 60 tests, with 3 failures`. All 3 at the first, dark, selection check |
| 52548779824 | `c0f0e8c` (second fix) | real test, 60 iterations | `Executed 60 tests, with 0 failures`, `** TEST SUCCEEDED **` |

**Correction.** The coder's note says both 60-runs used `c0f0e8c`. They did not. The 57/60 run used `9a9f074`, and the 60/60 run used `c0f0e8c`.

**What changed between them** (`git diff 9a9f074 c0f0e8c`):
- `9a9f074` ran the gated recovery only at the light check. `c0f0e8c` moved it into `recoverLostAppearance` and runs it at the dark check too. So the 3 dark-check failures were the same case B, and they were not handled yet.
- The window-style element moved from the top-left corner to the centre, and grew from 1x1 to 2x2 points. It is transparent and takes no touches.

**Cleanup.** `218af57` removed the probe, the temporary test and every `ci.yml` edit. `git diff c0f0e8c 218af57 -- App UITests` only deletes lines: the probe file, its two hooks and the temporary test. A normal PR run must still confirm that the full suite and all 31 screenshots pass with the new element on screen.

### D6 [planner-decided, H3] Finish with a pull request, not more diagnostics

The builder reuses the branch at `218af57` and opens one pull request against `main`. That starts the normal `pull_request` CI: `macos` and `ui-evidence`. No one adds a new commit or a `workflow_dispatch` trigger, and no one runs a diagnostic batch again. The inbox answers b3731e83 and b8a62056 require this.

If the normal `ui-evidence` run fails, read its log before any push. A failure in this test with `window=` showing the old value means case B came back. Then file `needs_input` with the log. Do not loosen the assertion. Any other failure, for example a screenshot test that hits the new element, gets a fix in the matching file only.

Rejected: run the coder again to repeat the 60-run batch on `218af57`. Apart from the deleted probe lines, the app and test code is the same as on `c0f0e8c`, so a repeat proves nothing new and costs about 20 minutes of the macOS runner.

## Context

The test sets the Simulator to dark, starts the app in System mode, and sees Catppuccin Frappé selected. It then sets light and waits up to 10 seconds for Notion Light to be selected (`UITests/ScreenshotTests.swift:201-231`, helper at `:372-379`).

The change passes through five layers:

1. The device: `XCUIDevice.shared.appearance`.
2. UIKit: the traits of the app's window scene and window.
3. SwiftUI: `colorScheme` in `SystemAppearanceReader` (`App/RootTabView.swift:160-174`).
4. The store: `ThemeStore.systemIsDark` and `themeID` (`App/ThemeStore.swift:26-48`).
5. The row: `isOnScreen` sets the selected trait (`App/Settings/SettingsTabView.swift:123-148`).

### What the CI logs show

I read the `ui-evidence` logs of the available runs. The current test has 19 distinct passing runs and 1 failing run.

| Measure after "Setting appearance mode to Light" | 19 passes | The failure |
|---|---|---|
| Selection checks needed | 1 in every run | 4, all false |
| Time until the first check | 3.5 to 8.1 s, one at 21.3 s | 5.3 s |
| Time until the last check | same as the first | 14.2 s |
| Time spent in the set call | 0.13 to 1.03 s | 2.05 s |
| Wait for the app to go idle | 0.08 to 0.67 s | 0.01 s |

- **Slow painting is unlikely.** The failing app was still wrong after 14.2 s. Most passes were right within 8.1 s.
- **Scrolling is not the cause.** The failing run found the Notion Light row at once and made no swipe.
- **The change was probably lost before the app repainted.** The app was idle at once in the failing run. This is a hint, not proof: the slow set call could also contain the repaint.
- **The losing layer is not known.** The logs do not record layers 1 to 4, and the job does not upload the `.xcresult`.

There is a precedent for a lost Simulator change. In HARN-4911 the first `XCUIDevice` change had no effect until CI set the appearance once at boot (the comment before `simctl ui ... appearance dark` in `.github/workflows/ci.yml`).

The planner runs on Linux and cannot run the Simulator. The cause must be measured in CI, so phase 1 does that and D2 fixes the response to each result in advance.

## Goals / Non-Goals

**Goals:**
- Name the layer that loses the change, with log evidence.
- Fix that layer and show repeated passes in the `ui-evidence` environment.

**Non-Goals:**
- A longer selection timeout, a skip, a whole-test retry or a softer assertion.
- Runner capacity and cancelled jobs. HARN-5056 (repeated pre-start cancellations of Simulator evidence) owns those.
- A visual change, so no design board is needed. No layout, colour or state is added.

## Decisions

### D1 [planner-decided, H3] Measure the layers with a temporary probe

Add the probe on the build branch only. Once a second, while the app runs with `-ui-fixtures`, it logs:

- the window scene's and the window's `traitCollection.userInterfaceStyle`;
- the last `colorScheme` that `SystemAppearanceReader` received;
- `ThemeStore.shared.systemIsDark` and `themeID`.

Use `Logger` with subsystem `appearance-probe`, level `notice` and `privacy: .public`. Other levels may not be stored, and other text is redacted. The probe must not add a view or observed state, because that could itself cause the repaint under test.

A temporary UI test starts the app once and switches dark and light six times. After each switch it prints the target, the value read back from `device.appearance`, and whether the expected row became selected within 10 seconds. When a row does not, it tries these recoveries in order and prints which one worked:

1. wait 10 more seconds;
2. set the opposite appearance, then the target again;
3. press Home, then activate the app.

The `ui-evidence` job temporarily runs only this test with `-test-iterations 30`, then prints the probe with `xcrun simctl spawn "$DEVICE_ID" log show --predicate 'subsystem == "appearance-probe"'`. That gives 180 switches in one job. Raise the job's `timeout-minutes` to 60 for this run.

Rejected: add a wait or retry now and see whether CI stays green. At about 1 failure in 20 runs, a green run proves little, and a retry can hide an app defect.

### D2 [planner-decided, H3] The measured layer selects the fix

Use the first layer that still holds the old value in a failing switch.

| Case | Failing switch shows | Fix |
|---|---|---|
| A | `device.appearance` reads back the old value | Test: confirm the device value after each set, and set it again at most twice while it is still old. Then fail with a clear message. |
| B | Device is new, scene or window trait is old | Test: the Simulator did not deliver the change. Apply the recovery from D1 that worked, once, and only behind the gate below. |
| C | Window trait is new, `colorScheme` or the store is old | App: `SystemAppearanceReader` also takes the style from UIKit, through a zero-size view that registers for `UITraitUserInterfaceStyle` changes and calls `setSystemIsDark`. |
| D | Store is new, the row is not selected | App: make the theme row its own `View` that takes `isOnScreen` as a value, so a changed value redraws the row. |
| E | The row becomes selected only after 10 s | App: find and remove the slow work in the repaint. Do not raise the timeout. |
| F | No failing switch | See D3. |

**Gate for case B.** The recovery may run only when the app's own window trait still has the old value. The app exposes that value, in debug builds with `-ui-fixtures` only, as an accessibility value the test can read. It must be read live, not from `ThemeStore` or `colorScheme`. Without this gate the recovery would hide a case C or D defect.

If more than one case occurs, fix each one. In every case the final `waitForSelected(notion)` stays, with its 10-second limit.

Rejected: apply all fixes at once. That adds unproven code to the app and leaves the cause unknown.

### D3 [planner-decided, H3] If the failure does not occur

Run the batch a second time. If 360 switches show no failure, apply case A only. It is safe without a proven cause: when the device reports light and the app stays dark, the test still fails. State in the pull request that the cause was not reproduced. Do not change app code in this case.

### D4 [planner-decided, H3] A failure message that names the layer

When the selection check fails in this test, the message also gives `device.appearance`. In case B it gives the window trait too. This is permanent, so the next failure does not need a new probe.

### D5 [planner-decided, H3] Repeat the real test before merge

After the fix, run the real test with `-test-iterations 60` in the temporary job. All 60 must pass. At the old rate of about 1 in 20, 60 clean runs would happen by luck about 5% of the time.

Then restore `ci.yml`, and get one normal green `ui-evidence` run on the final head.

This repeated Simulator run is needed because the fault is in the wiring between the device, UIKit and SwiftUI. No unit test can show it. It uses the existing UI test and adds no permanent test.

## Reuse

- `reveal`, `waitForSelected` and `text` in `UITests/ScreenshotTests.swift`: used as they are. `waitForSelected` has other callers, so extra message text is an optional argument.
- `SystemAppearanceReader` in `App/RootTabView.swift`: extended in case C only. It stays the one place that feeds the store.
- `ThemeStore.setSystemIsDark`: used as it is.
- The debug probe that HARN-4911 used and removed (commit `d74ccc9`) is prior art for the values to read. It added a visible text row, so D1 logs instead.
- Search terms: `colorScheme`, `userInterfaceStyle`, `ThemeStore`, `appearance`. No other reader of the system appearance exists.

## Active siblings

No sibling blocks this work. HARN-5015 (native Epic Chat screens) edits `ScreenshotTests.swift` and `ci.yml` in other places, and HARN-5056 only adds documents. Neither changes the code this fix reads.

## Risks / Trade-offs

- **R1** The probe changes timing and hides the fault -> it only logs, once a second, and D3 covers a run with no failure.
- **R2** The fault needs a busy runner after the long screenshot tests -> if the first batch shows no failure, run the two screenshot tests before the second batch.
- **R3** A new push cancels a running batch, because the workflow uses `cancel-in-progress` -> do not push until the batch ends.
- **R4** Temporary CI edits get merged -> task 3.2 compares `ci.yml` with `origin/main`.
- **R5** During a batch the screenshot files are missing and the job is red -> expected. Read the test results and the probe from the log.
