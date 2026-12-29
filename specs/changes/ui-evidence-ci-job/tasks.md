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
| `conductor-ios` | `~/Code/conductor-ios` | `feat/harn-4955-ui-evidence-ci-job` | Code changes — split the Simulator screenshot steps into a ui-evidence CI job; update AGENTS.md |
| `agentic-conductor` | `~/Code/agentic-conductor` | `main` | Not involved — its build gate already reads a check named ui-evidence (build_facts.py); no change there |
<!-- opsx:repos-table:end -->

## 1. Split the screenshot work into a `ui-evidence` job

<!-- opsx:phase-summary:1:begin -->
**Goal**: Give the screenshot work its own check run named exactly ui-evidence, green only when screens rendered and the artifact uploaded (design D1, D2).
**Input**: ci.yml at origin/main has one job, macos, holding the screenshot and upload steps.
**Output**: ci.yml has two jobs, macos (no screenshot steps) and ui-evidence (setup, screenshot tests, upload with if-no-files-found: error, artifact-id check).
**Validation**: The task 1.5 yaml assertion prints ok; actionlint (when installed) reports no errors.
<!-- opsx:phase-summary:1:end -->


- [ ] 1.1 In `.github/workflows/ci.yml`, add a job with id `ui-evidence` and no `name:` key
      (design D1): `runs-on: macos-15`, `timeout-minutes: 40`, the same `DEVELOPER_DIR` as
      `macos`, and steps Checkout (`actions/checkout@v4`), Install XcodeGen, Generate Xcode
      project, copied from the `macos` job. No `needs:`.
- [ ] 1.2 Move the "Run Simulator screenshot tests" step from `macos` into `ui-evidence`,
      after Generate Xcode project. Keep its script byte-for-byte (design D2).
- [ ] 1.3 Move the "Upload Simulator screenshots" step into `ui-evidence`. Keep
      `if: always()` and the artifact name `ios-simulator-screenshots`; add `id: upload`;
      change `if-no-files-found: warn` to `error` (design D2).
- [ ] 1.4 Add a last `ui-evidence` step "Check screenshots artifact uploaded" (default
      success condition) that exits 1 with an error message when
      `steps.upload.outputs.artifact-id` is empty (design D2). Pass the value through `env:`,
      not inline in the script.
- [ ] 1.5 Leave the `macos` job's id, name and other steps unchanged, including
      "Build iOS simulator app" and the sideload steps. Confirm no screenshot step is left in
      `macos` and no job other than the new one uses the `ui-evidence` id or name.
      Validation: `python3 -c "import yaml,sys; d=yaml.safe_load(open('.github/workflows/ci.yml')); j=d['jobs']; assert set(j)=={'macos','ui-evidence'}, j.keys(); assert 'name' not in j['ui-evidence']; print('ok')"`
      and, when available, `actionlint .github/workflows/ci.yml`.
<!-- opsx:tdd:1.5:begin -->
  - **Input**: python3 -c "import yaml; d=yaml.safe_load(open('.github/workflows/ci.yml')); j=d['jobs']; assert set(j)=={'macos','ui-evidence'}; assert 'name' not in j['ui-evidence']; print('ok')"; actionlint .github/workflows/ci.yml (when installed)
  - **Expected Output**: ok, exit 0; actionlint exit 0 with no findings
  - **Validation**: Both commands exit 0; grep -n 'Run Simulator screenshot tests' .github/workflows/ci.yml shows one hit, inside the ui-evidence job.
<!-- opsx:tdd:1.5:end -->

## 2. Docs

<!-- opsx:phase-summary:2:begin -->
**Goal**: Keep AGENTS.md true about where the screenshots are produced (design D3).
**Input**: AGENTS.md line 16 says CI uploads the artifact without naming a job.
**Output**: AGENTS.md line 16 names the ui-evidence job and its success rule.
**Validation**: git diff AGENTS.md shows a one-line change naming ui-evidence.
<!-- opsx:phase-summary:2:end -->


- [ ] 2.1 In `AGENTS.md` line 16, say the `ui-evidence` CI job runs the screenshot test and
      uploads the `ios-simulator-screenshots` artifact, and that its check is green only when
      the UI tests passed and all 17 PNG files were written and uploaded (design D3).

## 3. Verification

<!-- opsx:phase-summary:3:begin -->
**Goal**: Prove the new check on the PR's own CI run.
**Input**: Phases 1 and 2 committed and pushed.
**Output**: A green ui-evidence check with the ios-simulator-screenshots artifact, and a green macos check, both linked in the PR body.
**Validation**: gh pr checks <pr> lists ui-evidence pass and macos pass; the run's artifact list holds ios-simulator-screenshots with 17 PNG files.
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Push the branch and open the PR. In its CI run, confirm a `ui-evidence` check
      concluded `success` with the `ios-simulator-screenshots` artifact (17 PNG files)
      attached, and the `macos` check concluded `success`. Record both check links in the
      PR body.
<!-- opsx:tdd:3.1:begin -->
  - **Input**: gh pr checks <pr-number> --repo Shadowsong27/conductor-ios; gh run view <run-id> --repo Shadowsong27/conductor-ios
  - **Expected Output**: ui-evidence pass and macos pass; the run lists the artifact ios-simulator-screenshots
  - **Validation**: Both checks conclude success; the downloaded artifact holds 17 PNG files.
<!-- opsx:tdd:3.1:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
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
