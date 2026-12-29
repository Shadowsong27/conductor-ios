## Context

Recon was read-only, on 2026-12-29, against `origin/main @ 53ee6bf` and the GitHub Actions API for `Shadowsong27/conductor-ios` (public repo, GitHub-hosted runners only).

`.github/workflows/ci.yml` at `origin/main @ 53ee6bf`:

- `concurrency: group: ${{ github.workflow }}-${{ github.ref }}`, `cancel-in-progress: true` (lines 12-14). The group is per PR (`refs/pull/<n>/merge`) or per branch (`refs/heads/main`).
- Two jobs, both `runs-on: macos-15` (arm64), `timeout-minutes: 40`: `macos` and `ui-evidence`.
- `ui-evidence` checks 31 PNG files (15 screens x 2 themes + 1 switched-theme file) and uploads `ios-simulator-screenshots`.

### Queue evidence (GitHub Actions API)

| Run / attempt | Event, head | Job | Queued -> completed | Steps | Runner | Annotation |
|---|---|---|---|---|---|---|
| 52499264113 #1 | PR #17 `2165fae` | ui-evidence | 10:17:16 -> 10:32:17 (15 min) | 0 | none | "The job was not acquired by Runner of type hosted even after multiple attempts" |
| 52499264113 #2 | same | ui-evidence | 10:51:22 -> 11:06:23 (15 min) | 0 | none | same |
| 52499264113 #3 | same | ui-evidence | 11:08:23 -> 11:22:32 | 9 | hosted | success |
| 52510737257 #1 | push `main` `53ee6bf` | macos, ui-evidence | 11:27:27 -> 11:42:28 (15 min) | 0 | none | same, on both jobs |
| 52513254727 #1 | PR #18 `3c38bd6` | ui-evidence | 11:43:07 -> 11:58:08 (15 min) | 0 | none | same |
| 52513254727 #2 | same | ui-evidence | 12:02:53 -> 12:17:54 (15 min) | 0 | none | same |
| 52513254727 #3 | same | ui-evidence | queued since 12:26:27 | 0 | none | (still queued at recon) |

Every one of these jobs also carries the notice "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times." In the same runs the sibling `macos` job got a runner (for example 52513254727 #1 `macos` started 11:53:11 and passed).

### Concurrency cancellations look different

Runs 52497789512 and 52490235681 (PR #17) were cancelled by the concurrency group. Their annotation is "Canceling since a higher priority waiting request for CI-refs/pull/17/merge exists". This is the intended obsolete-head cancellation. None of the three runs in the ticket has this annotation.

### Conclusion

The cause is external: GitHub did not assign a hosted macOS arm64 runner within its acquisition window (about 15 minutes), then cancelled the job. `ci.yml` did not cause it: the concurrency group did not fire, and `timeout-minutes` only counts time after a runner starts. A rerun of the same run can succeed (52499264113 attempt 3).

## Goals / Non-Goals

**Goals:**
- Record the diagnosis and the evidence in the repo.
- Give a bounded recovery procedure that a human or an agent can follow.
- Show, on the build PR, that `ui-evidence` completes and uploads both theme sets.
- Report the unresolved capacity separately.

**Non-Goals:**
- Changing `ci.yml`, the runner label, job names or required checks.
- Fixing GitHub capacity (not repo-controlled).
- Any automation that reruns jobs (it would need `actions: write`).

## Decisions

**D1 [planner-decided, H3] Leave `.github/workflows/ci.yml` unchanged.** The evidence above shows no repo-controlled cause.
Rejected options:
- Drop `cancel-in-progress` or widen the concurrency group: not the cause, and it would stop obsolete heads being cancelled, which the ticket requires.
- Move to `macos-15-intel` or another runner label: a runner/host change, which the ticket forbids. It also changes the Simulator architecture the evidence is produced on.
- Merge `macos` and `ui-evidence` into one job to halve macOS demand: renames or removes a required check, which the ticket forbids.
- Add a workflow that reruns jobs on "not acquired": needs `actions: write`, a new permission the ticket forbids.
- Raise `timeout-minutes`: it does not govern queue time, so it changes nothing.

**D2 [planner-decided, H3] Put the procedure in a new `docs/ci-runner-capacity.md`, linked from `README.md`.** `docs/` already holds repo docs (`docs/design/`), and README line 11 already names `ci.yml`, so one link line sits there. Rejected: a long README section (README is a user guide, the procedure is ops detail); `AGENTS.md` (it holds invariants, not runbooks).

**D3 [planner-decided, H3] The recovery bound is 3 reruns of failed jobs per run, each started only after the previous attempt has finished.** One attempt costs about 15 minutes before GitHub gives up, so 3 reruns cap the wait near one hour. 52499264113 recovered on its 2nd rerun. After the bound: stop, report the capacity incident with the run ids and annotations, and leave the PR waiting. Rejected: unbounded reruns (the ticket asks for a bounded procedure); one rerun only (the evidence shows two can be needed).

**D4 The doc states how to classify a cancelled or failed job, using only the existing `gh` API reads:**
- runner not acquired: `conclusion=cancelled`, 0 steps, empty `runner_name`, annotation "The job was not acquired by Runner of type hosted even after multiple attempts" -> recover with the procedure;
- obsolete head: annotation "Canceling since a higher priority waiting request for CI-refs/... exists" -> do nothing; the newer run is the one that counts;
- genuine failure: steps ran and a step failed -> fix the code; never rerun to hide it.
A rerun is allowed only when the run's head SHA is still the PR's current head (or `main`'s current head for a push run).

**D5 Report the unresolved capacity as a declared ops ticket**, blocked by HARN-5056. It recovers the queued PR #18 run and the failed `main` run with the procedure and records the outcome. It is not a build task, because those runs belong to other heads.

**D6 No UI change.** No page or component changes, so no board, Visual Delta or render task. The `ui-evidence` run on the build PR is CI proof, not a UI render check.

**D7 No tests.** The change is docs only. Its proof is the CI run on the build PR (HARN-2652: no TC for a document).

## Reuse

Searched `origin/main` for `capacity`, `rerun`, `not acquired`, `runner`, `concurrency` in `*.md`, `docs/`, `.github/`: only `ci.yml` lines 12-14 (the concurrency block, left as-is) and README line 11 (the CI line, extended with a link). No existing runbook or recovery doc. Overlapping component: none to extend or refactor.

## Risks / Trade-offs

- **R1** Capacity may still be short while the build PR runs, so `ui-evidence` may not start -> the builder applies the procedure (up to 3 reruns). If the bound is spent, it reports the run ids and stops; it never waives screenshots or bypasses the merge gate.
- **R2** The public-repo hygiene guard (`repo-guards.yml`) fails on internal hostnames or private IPs -> the doc names only GitHub run ids, PR numbers and public URLs, and the builder runs the guard patterns over the doc before pushing.
- **R3** GitHub may change the annotation wording -> the doc gives the structural signs (0 steps, empty runner, cancelled) first and the text second.
- **R4** Run ids in the doc go stale over time -> they are kept as dated evidence for HARN-5056, not as live status.
