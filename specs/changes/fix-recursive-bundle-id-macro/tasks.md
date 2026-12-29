# Tasks: fix the recursive bundle identifier macro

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
| `conductor-ios` | `workspace root` | `fix/harn-4834-bundle-id-macro` | Code changes — build configuration, sideload script, CI and docs |
<!-- opsx:repos-table:end -->


## 1. CI check

<!-- opsx:phase-summary:1:begin -->
**Goal**: Show the fault before the fix and guard all identifier paths.
**Input**: `origin/main` with the recursive assignment.
**Output**: A CI step that checks both Xcode versions, and a recorded result for the old config.
**Validation**: The CI run on the first push shows the step's result for each path.
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add a "Check bundle identifier settings" step to the macOS job in `.github/workflows/ci.yml`, after project generation: resolve the app target's identifier for the three paths in the D1 table with Xcode 16.4 and Xcode 26.3, print each result, and fail on a mismatch or a crash (D3)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: `xcodebuild -showBuildSettings -json -project ConductorMobile.xcodeproj -scheme ConductorMobile -configuration <name>`, plus `CONDUCTOR_BUNDLE_ID=com.example.override` for `Sideload`; run once per Xcode version
  - **Expected Output**: Neutral identifier with no local file; the local file's identifier with one; `com.example.override` for `Sideload` with the local file still present
  - **Validation**: After phase 2, the CI step exits 0 and its log shows three matching values for each Xcode version
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Push the step before the fix and record its CI result for the old `Config/Base.xcconfig`, with the run link and the Xcode 26.3 exit status, for the PR body. The `Sideload` rows are expected to fail at this point (R1)

## 2. Configuration and script

<!-- opsx:phase-summary:2:begin -->
**Goal**: Remove the recursion and keep the precedence.
**Input**: The check from phase 1.
**Output**: The `Sideload` configuration, a non-recursive `Base.xcconfig` and an updated script.
**Validation**: Both new CI steps and the existing sideload step pass.
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Remove the self-referencing assignment and its comment from `Config/Base.xcconfig`, add `Config/Sideload.xcconfig`, and register the `Sideload` release-type configuration in `project.yml` under `configs` and the target's `configFiles` (D1)
- [x] 2.2 Make `scripts/build-sideload.sh` use `Sideload` when a bundle identifier is given and `Release` otherwise, for both `-configuration` and the unsigned product path, and update the comment that says `Config/Base.xcconfig` maps the setting (D2)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: `bash -n scripts/build-sideload.sh`, then `./scripts/build-sideload.sh` on the CI runner with and without `PRODUCT_BUNDLE_IDENTIFIER`
  - **Expected Output**: Both runs write `build/ConductorMobile-unsigned.ipa`; the products are under `Sideload-iphoneos` and `Release-iphoneos` respectively
  - **Validation**: The existing sideload CI step and the step from 2.3 both pass
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 Add a "Check sideload bundle identifier override" step to `.github/workflows/ci.yml`, after the existing sideload step: build with the environment override while a local signing file is present, then compare the app and SwiftTerm bundle identifiers (D3, R2)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: A temporary `Config/LocalSigning.xcconfig` with `PRODUCT_BUNDLE_IDENTIFIER = com.example.localtest`, then `PRODUCT_BUNDLE_IDENTIFIER=com.example.override ./scripts/build-sideload.sh`
  - **Expected Output**: The app's `CFBundleIdentifier` is `com.example.override`; the one in `SwiftTerm_SwiftTerm.bundle` is non-empty and different
  - **Validation**: The CI step prints both identifiers and exits 0; the temporary signing file is removed
<!-- opsx:tdd:2.3:end -->

## 3. Documentation and proof

<!-- opsx:phase-summary:3:begin -->
**Goal**: Keep the instructions correct and record the evidence.
**Input**: A passing phase 2.
**Output**: An updated README and example file, and a PR body with evidence.
**Validation**: `git grep -n 'default=$(PRODUCT_BUNDLE_IDENTIFIER)' -- Config` prints nothing, and the macOS CI job is green.
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Update `README.md` (the repository list and the Signing section) and the comments in `Config/LocalSigning.xcconfig.example`: the local file still sets `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER`, and the script's environment value wins through the `Sideload` configuration (D1)
- [ ] 3.2 Confirm that the PR's macOS CI job is green, and put the before and after results from both Xcode versions in the PR body (D3, R1)

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-27
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 3 task(s)
- 0 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
