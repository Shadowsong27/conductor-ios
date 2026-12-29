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
| `conductor-ios` | `~/conductor-ios` | `feat/harn-5056-ci-runner-capacity` | Code changes — new docs/ci-runner-capacity.md and one README.md line; ci.yml unchanged |
<!-- opsx:repos-table:end -->

## 1. Write the capacity runbook

<!-- opsx:phase-summary:1:begin -->
**Goal**: Record the external-capacity diagnosis, the job classification and the bounded recovery procedure in the repo.
**Input**: origin/main with ci.yml unchanged; queue evidence in design.md Context.
**Output**: docs/ci-runner-capacity.md and a README link line.
**Validation**: git diff --stat origin/main lists only docs/ci-runner-capacity.md and README.md; the hygiene grep prints nothing.
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Create `docs/ci-runner-capacity.md` with these sections (design.md Context, D3, D4):
      `Diagnosis (HARN-5056, 2026-12-29)` with the queue-evidence table from design.md;
      `How to classify a cancelled or failed job` with the three cases of D4 and the read commands
      `gh api repos/Shadowsong27/conductor-ios/actions/runs/<run>/jobs --jq '.jobs[]|{id,name,conclusion,runner_name,steps:(.steps|length)}'`
      and `gh api repos/Shadowsong27/conductor-ios/check-runs/<job id>/annotations --jq '.[].message'`;
      `Bounded recovery procedure`: confirm the head SHA is still current, check https://www.githubstatus.com for an Actions incident,
      run `gh run rerun <run> --failed -R Shadowsong27/conductor-ios`, wait for the attempt to finish, repeat at most 3 times per run,
      then stop and report the run ids, attempts and annotations as a capacity incident;
      `Never` list: no merge bypass, no waived or skipped screenshots, no new workflow permissions, no runner label or host change,
      no paid capacity, no disabling `cancel-in-progress`.
      State that `ci.yml` was left unchanged and why (design.md D1). Use only run ids, PR numbers and public URLs (R2).
      Validation: `git diff --name-only origin/main -- . ":!specs"` prints only `README.md` and `docs/ci-runner-capacity.md`.
- [x] 1.2 In `README.md`, after the `.github/workflows/ci.yml` bullet (line 11), add one bullet:
      `docs/ci-runner-capacity.md` — what to do when a macOS CI job is cancelled before any step runs.
      Validation: `grep -n 'ci-runner-capacity' README.md` prints one line.
- [x] 1.3 Run the hygiene patterns over the new doc before pushing (R2).
      Validation: `grep -nEi 'homelab|dev-devmachine|devmachine|prod-core|macbookpro|yingchi|192\.168\.|10\.[0-9]+\.[0-9]+\.[0-9]+|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.' docs/ci-runner-capacity.md README.md` prints nothing.

## 2. Show ui-evidence completes on the PR

<!-- opsx:phase-summary:2:begin -->
**Goal**: Prove the required ui-evidence job completes on a PR and uploads both theme sets, recovering capacity failures only within the bound.
**Input**: Phase 1 pushed and the PR opened.
**Output**: A CI run with macos and ui-evidence green, the 31-file artifact checked, and a PR body with the evidence.
**Validation**: gh run view shows both jobs success; the artifact counts are 15, 16 and 31.
<!-- opsx:phase-summary:2:end -->


- [ ] 2.1 **[OPS]** Open the PR and wait for the `CI` run on its head. If `ui-evidence` (or `macos`) ends `cancelled` with 0 steps and the
      "not acquired" annotation, follow the procedure from 1.1 (at most 3 reruns, R1). If the bound is spent, stop and report the
      run ids and annotations in the hand-off; never bypass the gate or waive screenshots.
      Validation: `gh run view <run> -R Shadowsong27/conductor-ios --json jobs --jq '.jobs[]|[.name,.conclusion]'` shows `macos success` and `ui-evidence success`.
<!-- opsx:tdd:2.1:begin -->
  - **Input**: gh run view <run> -R Shadowsong27/conductor-ios --json jobs --jq '.jobs[]|[.name,.conclusion]'
  - **Expected Output**: ["macos","success"] and ["ui-evidence","success"]
  - **Validation**: Both jobs success within at most 3 reruns of failed jobs; otherwise stop and report the run ids and annotations.
<!-- opsx:tdd:2.1:end -->
- [ ] 2.2 Confirm the `ios-simulator-screenshots` artifact holds both theme sets.
      Validation: `gh run download <run> -R Shadowsong27/conductor-ios -n ios-simulator-screenshots -D /tmp/harn5056-shots && ls /tmp/harn5056-shots | grep -c '^notion-light-'` prints 15,
      the same with `'^catppuccin-frappe-'` prints 16, and `ls /tmp/harn5056-shots | wc -l` prints 31.
<!-- opsx:tdd:2.2:begin -->
  - **Input**: gh run download <run> -R Shadowsong27/conductor-ios -n ios-simulator-screenshots -D /tmp/harn5056-shots; ls /tmp/harn5056-shots
  - **Expected Output**: 15 notion-light-*.png, 16 catppuccin-frappe-*.png, 31 files in total
  - **Validation**: The three counts match exactly.
<!-- opsx:tdd:2.2:end -->
- [ ] 2.3 Write the PR body: the diagnosis (external hosted macOS arm64 capacity, not `ci.yml`), the run id and attempt count of 2.1,
      the artifact check of 2.2, and a line that the unresolved capacity is tracked in the separate ops ticket (design.md D5).
      Validation: `gh pr view <pr> -R Shadowsong27/conductor-ios --json body --jq .body | grep -c 'ios-simulator-screenshots'` prints at least 1.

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
- 1 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
