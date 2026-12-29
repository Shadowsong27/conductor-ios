# macOS CI runner capacity

## Diagnosis (HARN-5056, 2026-12-29)

Recon was read-only against `Shadowsong27/conductor-ios` and the public GitHub
Actions API. The `ui-evidence` job (and once the `macos` job) was cancelled before
any step ran. The cause is **external**: GitHub did not assign a hosted macOS
arm64 runner within its acquisition window (about 15 minutes), then cancelled the
job. `.github/workflows/ci.yml` was left unchanged.

### Queue evidence

| Run / attempt | Event, head | Job | Queued -> completed | Steps | Runner | Annotation |
|---|---|---|---|---|---|---|
| 52499264113 #1 | PR #17 `2165fae` | ui-evidence | 10:17:16 -> 10:32:17 (15 min) | 0 | none | "The job was not acquired by Runner of type hosted even after multiple attempts" |
| 52499264113 #2 | same | ui-evidence | 10:51:22 -> 11:06:23 (15 min) | 0 | none | same |
| 52499264113 #3 | same | ui-evidence | 11:08:23 -> 11:22:32 | 9 | hosted | success |
| 52510737257 #1 | push `main` `53ee6bf` | macos, ui-evidence | 11:27:27 -> 11:42:28 (15 min) | 0 | none | same, on both jobs |
| 52513254727 #1 | PR #18 `3c38bd6` | ui-evidence | 11:43:07 -> 11:58:08 (15 min) | 0 | none | same |
| 52513254727 #2 | same | ui-evidence | 12:02:53 -> 12:17:54 (15 min) | 0 | none | same |
| 52513254727 #3 | same | ui-evidence | queued since 12:26:27 | 0 | none | (still queued at recon) |

Every one of these jobs also carries the notice "Due to capacity constraints,
jobs targeting macOS arm64 runners may experience longer queue times." In the
same runs the sibling `macos` job got a runner (for example 52513254727 #1
`macos` started 11:53:11 and passed).

### Concurrency cancellations look different

Runs 52497789512 and 52490235681 (PR #17) were cancelled by the concurrency
group. Their annotation is "Canceling since a higher priority waiting request
for CI-refs/pull/17/merge exists". This is the intended obsolete-head
cancellation. None of the three runs above has this annotation.

### Why `ci.yml` was left unchanged

- The concurrency group (`group: ${{ github.workflow }}-${{ github.ref }}`,
  `cancel-in-progress: true`) did not fire; removing it would stop obsolete heads
  from being cancelled, which the workflow must keep doing.
- `timeout-minutes` only counts time after a runner starts, so it does not govern
  queue time.
- Moving to another runner label would be a runner or host change and would
  change the Simulator architecture the evidence is produced on.
- Merging `macos` and `ui-evidence` would rename or remove a required check.
- An automatic rerun workflow would need `actions: write`, a new permission that
  is not allowed.

A rerun of the same run can succeed (52499264113 attempt 3).

## How to classify a cancelled or failed job

Read the jobs of a run and their annotations with the GitHub CLI:

```bash
gh api repos/Shadowsong27/conductor-ios/actions/runs/<run>/jobs \
  --jq '.jobs[]|{id,name,conclusion,runner_name,steps:(.steps|length)}'
gh api repos/Shadowsong27/conductor-ios/check-runs/<job id>/annotations \
  --jq '.[].message'
```

Look at the structural signs first, then the annotation text (GitHub may reword
the annotation):

1. **Runner not acquired** — `conclusion` is `cancelled`, 0 steps, empty
   `runner_name`, and the annotation reads "The job was not acquired by Runner
   of type hosted even after multiple attempts". This is the external capacity
   case: recover with the bounded procedure below.
2. **Obsolete head** — the annotation reads "Canceling since a higher priority
   waiting request for CI-refs/... exists". Do nothing; the newer run is the one
   that counts.
3. **Genuine failure** — steps ran and a step failed. Fix the code; never rerun
   to hide it.

A rerun is allowed only when the run's head SHA is still the PR's current head,
or `main`'s current head for a push run.

## Bounded recovery procedure

1. Confirm the run's head SHA is still current (the PR's current head, or
   `main`'s current head for a push run).
2. Check <https://www.githubstatus.com> for an Actions incident.
3. Rerun the failed jobs only:

   ```bash
   gh run rerun <run> --failed -R Shadowsong27/conductor-ios
   ```

4. Wait for the attempt to finish, then classify it again with the commands
   above. Rerun only if it is still a "runner not acquired" cancellation. If a
   runner was acquired and a step failed, it is a genuine failure: fix the code
   and do not rerun.
5. Repeat at most **3 reruns per run**. After the third rerun, report a capacity
   incident (run ids, attempts and annotations) only if that attempt still
   shows the runner-acquisition cancellation. If it shows a genuine failure,
   handle it as one.

## Never

- Never bypass the merge gate or merge with required checks failing.
- Never waive or skip screenshots.
- Never add workflow permissions.
- Never change the runner label or move to another host.
- Never buy or request paid capacity.
- Never disable `cancel-in-progress`.
