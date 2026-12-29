## Why

Conductor's build gate accepts a SwiftUI pull request when a check run named exactly
`ui-evidence` concluded `success` (agentic-conductor `src/conductor/orchestration/build_facts.py`
`_UI_EVIDENCE_CHECK_NAME = "ui-evidence"`, `ui_evidence_check_passed`, HARN-4907 D4).
In conductor-ios the Simulator screenshot steps sit inside the single `macos` job, so no
check run carries that name and the gate can never pass on the check. HARN-4955 asks for a
`ui-evidence` check that is green only when the screens were really rendered and uploaded.

## What Changes

- Add a new job `ui-evidence` to `.github/workflows/ci.yml`. It generates the project,
  runs the Simulator screenshot UI tests, checks that all 17 PNG files exist, and uploads
  the `ios-simulator-screenshots` artifact.
- The job succeeds only when the UI tests passed, all 17 screenshots are present, and the
  artifact upload succeeded (`if-no-files-found: error` plus an artifact-id check).
- Move the two screenshot steps out of the `macos` job. The `macos` job keeps its name and
  its compile, unit-test, bundle-id and sideload steps. It never uses the `ui-evidence` name.
- Update the screenshot line in `AGENTS.md` to name the `ui-evidence` job.

## Impact

- Files: `.github/workflows/ci.yml`, `AGENTS.md`.
- CI: one more `macos-15` runner per pull request and push to `main`, running in parallel
  with `macos`. The repo is public, so runner minutes are not billed.
- Check names: `macos` stays. `ui-evidence` is new. `main` has no branch protection
  (`gh api .../branches/main/protection` returns 404), so no required-check list changes.
- No app or `ConductorCore` code changes.
