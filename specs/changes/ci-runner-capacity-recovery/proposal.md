## Why

The conductor-ios `ui-evidence` job (and once the `macos` job) was cancelled again and again before any step ran. HARN-5056 asks for the cause, a fix if the repo controls it, and otherwise queue evidence plus a bounded recovery procedure. Recon shows the cause is GitHub-hosted macOS arm64 runner capacity, not `ci.yml`. Operators and agents need a written way to tell this apart from a real failure or an obsolete-head cancellation, and a capped way to recover.

## What Changes

- New doc `docs/ci-runner-capacity.md`:
  - the diagnosis with the queue evidence for runs 52499264113, 52513254727 and 52510737257;
  - how to tell the three kinds of cancelled/failed job apart (runner not acquired, obsolete head, genuine failure);
  - a bounded recovery procedure (`gh run rerun --failed`, at most 3 reruns per run, then stop and report);
  - what is never allowed (no merge bypass, no waived screenshots, no new permissions, no runner or host change).
- `README.md`: one line pointing at the new doc next to the existing CI line.
- `.github/workflows/ci.yml` is **not** changed. The concurrency group and `cancel-in-progress: true` stay, so obsolete heads are still cancelled.
- The build PR itself shows the `ui-evidence` job completing and uploading `ios-simulator-screenshots` with both theme sets (notion-light and catppuccin-frappe), using the procedure if capacity fails.
- The unresolved capacity is reported separately as a declared ops ticket.

## Impact

- Files: `docs/ci-runner-capacity.md` (new), `README.md` (one line). No app, package, test or workflow code.
- No new permissions, secrets, runners, paid capacity or host changes.
