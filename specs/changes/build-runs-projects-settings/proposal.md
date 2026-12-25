## Why

The Runs tab still shows one count and the line "The full view is not in this build." An operator on the phone cannot see which runs are live, stop a stuck run, move one to another host, or check a project's epics. The Settings sheet cannot test the push webhook, which is the app's only alert channel without paid APNs. Wave 4b (HARN-4715, epic HARN-4692) closes that gap and makes the app cheaper on the battery.

## What Changes

- `ConductorCore` gains models for `GET /api/v1/runs`, a small subset of `GET /api/v1/state`, and the tracker's project and item lists.
- `ConductorAPIClient` gains `runs`, `daemonState`, `projects`, `projectEpics`, `stopRun` and `handOverRun`. It also gains query-string support and one shared JSON POST helper.
- `ConductorCore` gains `RunsCore`, `ProjectsCore`, `PushTestCore`, `ForegroundPoller` and `AppPreferences`. They hold all the logic, so `swift test` covers it on Linux.
- The Runs tab shows a `Runs | Projects` switch:
  - **Runs** lists the runs that need you first, then running runs, then finished runs, with a dispatch-paused banner and service health.
  - A running row can be stopped or handed over. Each action asks for confirmation first.
  - **Projects** lists the projects. A tap opens a project's epics with their status.
- The Settings sheet gains three sections:
  - Capabilities: the server's version, whether auth is required, and the three terminal capability flags.
  - Notifications: a **Test Push Alert** button with a clear result line.
  - Preferences: auto-refresh interval and the Runs time window, stored in `UserDefaults`.
- Polling follows `scenePhase`. A view polls only while it is visible and the app is active, refreshes at once on wake, polls half as often in Low Power Mode, and stops in the background.
- `scripts/build-sideload.sh` prints install steps after a build. `README.md` describes the new tabs, the push test and sideload upkeep.

No breaking change. No server change: every endpoint already exists on `agentic-conductor` `main`.

## Impact

- Code: `Packages/ConductorCore/` (models, client, cores, tests) and `App/` (Runs tab, Settings sheet, app session).
- APIs used (read and operator actions): `/api/v1/runs`, `/api/v1/state`, `/api/v1/runs/{id}/stop`, `/api/v1/runs/{id}/hand-over`, `/api/tracker/v1/projects`, `/api/tracker/v1/projects/{id}/items`, `/api/v1/notifications/test`.
- Depends on HARN-4700 (terminal and Session Inbox). This change builds on the `ServerGate` / `PlaceholderList` split that HARN-4700 makes in `App/RootTabView.swift`.
- Docs: `README.md`. Scripts: `scripts/build-sideload.sh`.
