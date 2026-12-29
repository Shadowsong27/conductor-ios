# Proposal: fix the flaky System appearance UI test

## Why

`testSystemModeFollowsDeviceAppearance` failed in CI run 52524164037, attempt 1, and passed in attempt 2 on the same commit. A red `ui-evidence` check then says nothing about the pull request. The failure can also hide a real defect: an app that keeps the dark theme after the phone goes light.

## Status at re-plan (2026-12-29)

The fix is built and pushed on `fix/harn-5096-system-appearance-flake` at `218af57`. The cause was measured as case B: the Simulator lost the change. The fix passed 60 of 60 repeats. The only work left is one normal `ui-evidence` run on a pull request, then review. This re-plan stops any rework of the diagnostics.

## What Changes

- Find the layer that loses the dark-to-light change, with a temporary probe and a repeated run in CI.
- Fix that layer: the app if the app misses the change, or the test if the Simulator never delivers it.
- Make the test's failure message name the device appearance, so a later failure is not ambiguous.
- Keep the assertion that Notion Light is selected, and its 10-second limit.
- Remove the probe and the repeated run before merge.

## Impact

- **Code:** `UITests/ScreenshotTests.swift`, and only the app file that the measured cause needs (most likely `App/RootTabView.swift` or `App/Settings/SettingsTabView.swift`).
- **CI:** temporary edits to `.github/workflows/ci.yml` on the build branch. The merged diff does not change that file.
- **Users:** no visual change. If the app is at fault, System mode follows the phone every time.
