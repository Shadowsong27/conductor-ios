## Context

Recon at `origin/main @ 0a447f5`.

- `.github/workflows/ci.yml:17` defines one job, `macos` (`macos-15`, `DEVELOPER_DIR`
  Xcode 16.4 at line 21). It runs `swift test`, installs XcodeGen (line 29), checks
  xcconfig self-references, runs `xcodegen generate` (line 70), checks bundle identifiers,
  builds the Simulator app (line 160), runs the screenshot UI tests (line 163), uploads
  `ios-simulator-screenshots` with `if: always()` and `if-no-files-found: warn`
  (lines 219-225), then builds and checks the sideload IPA (line 227 onward).
- The screenshot step already fails when any of the 17 PNG files is missing, or when
  `xcodebuild test` failed. The upload step only warns when there are no files, so a run
  can be green with no artifact if the step layout changes.
- The consumer is agentic-conductor `build_facts.py:54` `_UI_EVIDENCE_CHECK_NAME = "ui-evidence"`
  and `build_facts.py:298` `ui_evidence_check_passed`: a check whose name equals
  `ui-evidence` (or ends with `/ ui-evidence`) and whose conclusion is `success`.
  `skipped` does not count (`tests/unit/test_build_facts.py:910`).
- A GitHub Actions check run is named after the job's `name:`, or its job id when there
  is no `name:`.
- `main` has no branch protection and no rulesets (`gh api` 404 / `[]`), so `macos` is not
  a required check today. Keeping its name still avoids surprising anyone who watches it.

## Goals / Non-Goals

**Goals:**
- A check run named exactly `ui-evidence` exists on every pull request and push to `main`.
- It concludes `success` only when the UI tests passed, all 17 screenshots exist, and the
  `ios-simulator-screenshots` artifact was uploaded.
- The `macos` check keeps its name and keeps everything except the screenshot work.

**Non-Goals:**
- Changing the screenshot list, the UI tests, or the fixtures.
- Changing agentic-conductor's gate (it already reads `ui-evidence`).
- Adding branch protection or required checks.

## Decisions

### D1 [planner-decided, H3] A separate `ui-evidence` job, not a renamed `macos` job

Add a job with id `ui-evidence` and no `name:` key, so the check run is `ui-evidence`.
Move the "Run Simulator screenshot tests" and "Upload Simulator screenshots" steps into it.
It runs in parallel with `macos` (no `needs:`).

Rejected:
- **Rename `macos` to `ui-evidence`.** It breaks the `macos` check name the triage note asks
  to keep. It would also turn unit-test, bundle-id or sideload failures into a red
  `ui-evidence`, so the check would no longer mean "screens rendered".
- **`needs: macos`.** It adds the whole `macos` run time to the wall clock, and a failed
  `macos` makes `ui-evidence` `skipped`, which the gate already treats as not passed. No gain.
- **Keep the steps in `macos` too.** That runs the Simulator tests twice for no gain.

The new job repeats what it needs from `macos` (pattern copied from `ci.yml:17-31,70-71`):
`runs-on: macos-15`, `timeout-minutes: 40`, the same `DEVELOPER_DIR`, checkout,
`brew install xcodegen`, `xcodegen generate`. It skips the separate "Build iOS simulator
app" step: `xcodebuild test` builds the app and UI-test target itself. The `macos` job keeps
"Build iOS simulator app", so the compile-only check stays in `macos`.

### D2 [planner-decided, H3] Tie success to the upload

- Keep the screenshot step's script unchanged. It already exits non-zero when a file is
  missing or the tests failed.
- The upload step keeps `if: always()` (failed runs still upload what exists, for debugging),
  gets `id: upload`, and changes `if-no-files-found: warn` to `error`.
- Add a final step "Check screenshots artifact uploaded" that runs on success only and
  fails when `steps.upload.outputs.artifact-id` is empty. `actions/upload-artifact@v4`
  sets the `artifact-id` output when it uploads.

So the job is green only when the tests step and the upload step both succeeded and an
artifact id exists. A failure in any of them makes the job, and so the check, `failure`.

Rejected: checking the artifact through the REST API in a later job. It needs
`actions: read` and another runner, and the step output already proves the upload.

### D3 Keep `AGENTS.md` true

`AGENTS.md:16` says CI uploads the artifact on every pull request. Add that the
`ui-evidence` job does it, and that its check is green only when all 17 PNG files were
written and uploaded. One-line edit.

## Reuse

- Reused as-is: the screenshot step script and the upload step from `ci.yml:163-225`
  (moved, not rewritten); the runner, Xcode and XcodeGen setup from `ci.yml:17-31,70-71`.
- Search: `git grep -n "ui-evidence\|ios-simulator-screenshots" origin/main` in conductor-ios
  finds only `AGENTS.md:16` and `ci.yml`. No other workflow or composite action exists
  (`.github/workflows/ci.yml` is the only file under `.github/`).
- Not a UI change: no rendered view changes, so no `## Visual Delta` and no render task.

## Tests

No unit or integration test: the change is CI configuration only. Its proof is the PR's
own CI run, which must show a green `ui-evidence` check with the
`ios-simulator-screenshots` artifact attached, and a green `macos` check.

## Risks / Trade-offs

- **R1** A second macOS job doubles macOS runner use per PR -> the repo is public, so
  minutes are free; jobs run in parallel, so wall time does not grow.
- **R2** The new job could miss a setup step `macos` performs before the tests (for example
  a step that creates files the test target needs) -> only checkout, XcodeGen and
  `xcodegen generate` come before the build today; the bundle-id check creates and removes
  a temporary `LocalSigning.xcconfig` and leaves nothing behind. The PR's CI run proves it.
- **R3** The `artifact-id` output name could differ -> it is the documented output of
  `actions/upload-artifact@v4`; if the check step fails on a good run, the CI log shows it
  at once.
- **R4** HARN-4953 (Coding Chat UI overhaul) may add screenshots and edit the 17-file list
  in the same step -> a textual merge conflict only, not a dependency (conductor-ops DR7);
  whichever lands second rebases.
