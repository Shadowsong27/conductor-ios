## Context

Evidence: `conductor-ios` `origin/main` @ `79ee615`. `agentic-conductor` `origin/main` @ `00d216eee` (the deployed build is `2d77fdaa`). `AGENTS.md` and `V1_SPEC.md` bind this plan. Sibling plan HARN-4700 is on branch `specs/build-terminal-session-inbox` @ `e34aa80`.

**UI board.** None exists. Epic HARN-4692's auto-drive policy says `ui_design_board: waived` and `low_stakes_defaults: decide_and_log`. Source: the `item_updated` event of 2026-12-25T15:14:26Z. `V1_SPEC.md` also says "UI Design Boards: Waived". The look is therefore decided here, under the epic's guardrails: native HIG, zinc surfaces, muted healthy zeroes, amber for needs-you.

**Current app.** These are at `origin/main` @ `79ee615`:
- `App/RootTabView.swift:276` `RunsPanel` shows one `running_runs` count inside `ServerGatedContent`.
- `App/PairingSettingsSheet.swift` has pairing, connection health and Forget server.
- `ConductorAPIClient.swift:69` already has `sendTestNotification()`, but nothing calls it.
- `ConductorAPIClient.swift:79` `makeRequest` sets `components.query = nil`, so no call can send a query string.
- `ConductorMobileApp.swift` refreshes the summary on launch and when `scenePhase` becomes `.active`. Nothing polls.

**HARN-4700 changes these files first.** Its D14 splits `ServerGatedContent` into `ServerGate` (the unpaired state) and `PlaceholderList` (Desk, Conductor and Runs). Its inbox polls every 5 s from an App-side model. It extends `ConductorAPIClient` with a stream request and keeps `terminal.fontSize` in `UserDefaults`. This plan assumes that state of `main`.

**Server contracts** (`agentic-conductor` @ `00d216eee`)

| Contract | Source |
|---|---|
| `GET /api/v1/runs?status=all\|running\|finished&window=24h\|7d\|30d&limit=1..500` answers `{window, generated_at, workflows, runs[]}`. Running rows are never truncated. `limit` caps the finished rows | `server/control.py:3686` |
| Run row: `issue_identifier`, `title`, `workflow`, `agent`, `running`, `status`, `phase`, `started_at`, `finished_at`, `duration_seconds`, `heartbeat_seconds`, `tokens`, `host`, `pr_url`, `escalated`, `activity` (`working\|idle\|unknown\|null`), `needs_input` (`{count, reason}\|null`), `pr_wait`, `steps`, `long_warnings` | `control.py:3830-3860`, `frontend/src/lib/runs.ts:67` |
| A retry-queued row has `running: false` and no live process | `control.py:3783` |
| `POST /api/v1/runs/{id}/stop` answers `{stopped, issue_identifier, attempt_id, escalated}`. 404 `detail` is a string when no run is live. 503 when the tracker is off | `control.py:3950` |
| `POST /api/v1/runs/{id}/hand-over`, body `{target_host: null, reason: null}`, answers 202 `{handed_over: true, ...}`. 404 `no_live_run`; 409 `not_placeable` / `target_ineligible` with `{detail: {code, message}}`. A human actor is required | `server/run_hand_over.py:52,150-222` |
| `GET /api/v1/state` holds `paused`, `paused_reason`, `paused_at` and `service_health[]` of `{id, label, required, configured, status: ok\|degraded\|offline\|unconfigured, reason, impact, since}`, among many other keys | `control.py:2237,2645`, `frontend/src/lib/state-client.ts:209` |
| `GET /api/tracker/v1/projects` answers a list of items. Archived projects are left out by default | `conductor_tracker/api.py:775` |
| `GET /api/tracker/v1/projects/{id}/items?level=epic&limit=..&include_goal=false` answers `{items, total}` | `api.py:1285`, `contracts.py:1167` |
| Item: `id`, `level`, `key`, `title`, `rank`, `status` (22 values, `done` … `planned`), `updated_at`, and many more | `contracts.py:122,572,823` |
| `POST /api/v1/notifications/test` answers 200 `{sent, kind}`, 409 `{code: "notifications_not_configured"}`, or 502 `{code: "webhook_failed", error}`. A human actor is required | `server/notifications.py:38-66` |
| `require_human` reads `X-Actor-Kind`. The client already sends `human` / `ios-operator` | `server/actor.py:22`, `ConductorAPIClient.swift:92` |
| Both error shapes above are already parsed by `ConductorAPIClient.errorInfo` (`detail` dict, `detail` string, or root `code` + `error`) | `ConductorAPIClient.swift:182` |

No browser-behaviour guide applies: this is a native SwiftUI app.

## Goals / Non-Goals

**Goals:**
- See live and recent runs, and stop or hand over a live run, from the phone.
- See projects and their epics.
- Test the push webhook from Settings, and see what the server can do.
- Poll only when it is useful, so the app does not drain the battery.

**Non-Goals:**
- Choosing a host for a hand-over. The server's normal rule picks one; see D8.
- `End run`, pause and resume dispatch, run detail and step lists, and tracker writes.
- Background refresh, APNs and widgets.
- Moving HARN-4700's inbox polling onto `ForegroundPoller`. Its 5 s loop stays as it is.

## Decisions

### Core package

**D1 [planner-decided, H3] Logic lives in `ConductorCore` as `@MainActor` classes, each with a `State` value and an `onChange` callback.** This copies the `AppSessionCore` pattern (`Session/AppSessionCore.swift:3-43`), which HARN-4700 D1 also copies. The app wraps each core in a small `ObservableObject`, as `App/AppSession.swift` does. Per `AGENTS.md`: logic and sorting stay in the core so `swift test` runs on Linux.

```text
Sources/ConductorCore/
  Models/      RunModels.swift, DaemonStateSummary.swift, TrackerModels.swift
  Runs/        RunsCore.swift, ProjectsCore.swift
  Settings/    AppPreferences.swift, PushTestCore.swift
  Refresh/     ForegroundPoller.swift
App/Runs/      RunsTabView, RunsListView, RunRowView, ProjectsListView, ProjectDetailView, RunsModels
```

Rejected: actors, because every consumer runs on the main actor.

**D2 [planner-decided, H3] Forward-compatible model decoding.** Model names follow the server's nouns (A5): `RunsDocument`, `RunRow`, `RunNeedsInput`, `RunActivity`, `DaemonStateSummary`, `ServiceHealthEntry`, `ServiceHealthStatus`, `TrackerItem`, `TrackerItemList`, `TrackerItemStatus`.
- Every field except an id is `decodeIfPresent` with a default. This copies `MobileCapabilities.init(from:)` (`MobileSummary.swift`).
- Enums have an `unknown` case. A new server value decodes to `unknown`, so it cannot fail the whole list.
- A list row that fails to decode is skipped, not fatal. A `LossyArray` helper does this. It copies the web client's `parseRunsPayload` rule (`runs.ts:233`).
- `DaemonStateSummary` decodes only `paused`, `paused_reason`, `paused_at` and `service_health`. Every other `/state` key is ignored.
- `RunRow` leaves out `steps` and `long_warnings`. No view reads them.
- Dates go through `ConductorJSON`. It already parses six-digit fractions (`ModelDecodingTests.swift:135`).

**D3 [planner-decided, H3] Client changes.**
- `makeRequest` gains `query: [URLQueryItem] = []`. An empty list keeps today's URL exactly.
- One private `postJSON(path:body:)` holds the encode-and-POST code that `createTerminal` has today. `createTerminal` uses it too.
- New calls:

| Call | Request | Returns |
|---|---|---|
| `runs(window:limit:)` | `GET /api/v1/runs?status=all&window=<w>&limit=<n>` | `RunsDocument` |
| `daemonState()` | `GET /api/v1/state` | `DaemonStateSummary` |
| `projects()` | `GET /api/tracker/v1/projects` | `[TrackerItem]` |
| `projectEpics(projectID:)` | `GET /api/tracker/v1/projects/<id>/items?level=epic&limit=200&include_goal=false` | `TrackerItemList` |
| `stopRun(identifier:)` | `POST /api/v1/runs/<id>/stop` | `RunStopResult {stopped, escalated}` |
| `handOverRun(identifier:)` | `POST /api/v1/runs/<id>/hand-over` with `{"target_host":null,"reason":null}` | `RunHandOverResult {handedOver}` |

- Path ids go through the existing `percentEncodedSegment`.
- `limit` for runs is 100. A phone list needs no more, and the payload stays small.

**D4 [planner-decided, H3] `RunsCore`.**
- `reload()` reads `runs` and `daemonState` at the same time. Each part keeps its last good value when its own read fails. One error line shows the first failure. This copies HARN-4700 D11.
- An answer for old credentials or an older generation is dropped. This copies `AppSessionCore.refreshSummary` (`AppSessionCore.swift:85-112`).
- Sort into three sections:
  - **Needs you**: `escalated` or `needs_input != nil`, oldest `started_at` first.
  - **Running**: `running`, newest `started_at` first.
  - **Recent**: everything else, newest `finished_at` first.
- `stop(identifier)` and `handOver(identifier)`:
  - A second call for an identifier with an action in flight is ignored.
  - Success reloads, and returns a confirmation text: `Stopped HARN-1. The item is held in the Inbox.` or `Handed HARN-1 over. It restarts on another host.`
  - A 404 shows `HARN-1 has no live run any more.` and reloads.
  - A 409 shows the server's message.
  - Other errors use `AppSessionCore.message(for:)`.
- Only a row with `running == true` offers the actions. The server refuses a retry-queued row, because it has no live attempt.

**D5 [planner-decided, H3] `ProjectsCore`.**
- `reloadProjects()` sorts projects by title, with `key` shown beside it.
- `loadEpics(projectID)` stores epics per project:
  - Open epics come first, by `rank`.
  - Closed epics (`done`, `cancelled`, `failed`, `split`, `closed`) follow under "Closed".
- The credential and generation rules match D4.

**D6 [planner-decided, A4] `ForegroundPoller` and the polling values.**
- Inputs:
  - an `action: @MainActor () async -> Void`;
  - an interval read from `AppPreferences`;
  - a `PollClock` protocol (`now`, `sleep(seconds)`), so tests do not wait;
  - an `isLowPower: () -> Bool` closure.
- Inputs from the view: `setActive(Bool)` for `scenePhase == .active`, and `setVisible(Bool)` for appear and disappear.
- It loops only while active, visible and the interval is not Off. Low Power Mode doubles the interval.
- **Wake refresh:** a change to active-and-visible runs the action at once, unless the last run started under 2 s ago.
- It never runs two actions at once. Going inactive or invisible cancels the sleep. An action that is already running finishes.

| Value | Setting | Why |
|---|---|---|
| Default interval | 30 s | Runs change on a scale of minutes. The web console polls `/state` every 5 s (`state-client.ts:1`), but a phone pays for each request |
| Choices | Off, 15 s, 30 s, 60 s | Off is for operators who only pull to refresh |
| Low Power Mode | interval × 2 | Halves the radio wake-ups |
| Wake gap | 2 s | Avoids a double read when `.task` and the wake both fire |

The app passes `ProcessInfo.processInfo.isLowPowerModeEnabled` as `isLowPower`. The core does not read it, so the Linux tests stay deterministic.

**D7 [planner-decided, A1] `AppPreferences` lives in `ConductorCore` over a `PreferenceStore` protocol.**
- The protocol has `integer(forKey:)`, `string(forKey:)`, `object(forKey:)` and `set(_:forKey:)`. `UserDefaults` conforms to it in the core, because it is Foundation. Tests use an in-memory store.
- Keys:
  - `refresh.intervalSeconds`: 0 means Off; the allowed values are 0, 15, 30 and 60; the default is 30.
  - `runs.window`: `24h` or `7d`; the default is `24h`.
- A stored value outside its set reads as the default.
- HARN-4700's `terminal.fontSize` is left as it is. It uses the same `UserDefaults.standard`, under its own key.

Rejected: keeping the preferences in the App target with `@AppStorage`, because the poller in the core reads the interval and the core cannot see App code.

**D8 [planner-decided, H3] Hand-over always sends `target_host: null`.** The server's normal rule then picks an eligible host. A host picker would need `GET /api/v1/hosts` and its drain and revoke filter (`runs.ts:775-795`), for a rare action. The ticket asks for a guarded Hand-Over, not for a host choice. Rejected: copying the web dialog's host select. It is a later addition if it is needed.

**D9 [planner-decided, H3] `PushTestCore`.**
- `send()` calls `sendTestNotification()` and ignores a second tap while a send is running.
- It maps the answer to `PushTestState`:
  - `.sent(kind)` → `Test alert sent through <kind>.`
  - `.notConfigured` (409 code `notifications_not_configured`) → `No push webhook is set on the server. Set notifications in the server settings.`
  - `.failed(text)` (502 `webhook_failed`) → `The webhook refused the alert: <error>.`
  - Any other error → `AppSessionCore.message(for:)`.
- Changed credentials reset the state to idle.

### App

**D10 [planner-decided, board waived] Runs tab layout.**
- A segmented `Picker` with `Runs` and `Projects` sits at the top of the Runs tab. The tab stays the fourth of four.
- Rejected: a fifth tab, because the ticket places Projects in the Runs tab, and HIG keeps the tab bar to core sections.
- Runs is removed from HARN-4700's `PlaceholderList`, and `RunsPanel` is deleted. The tab stays inside `ServerGate`.

| Part | Look |
|---|---|
| Paused banner | `card` row with a 1 pt `needsYou` border: `Dispatch paused` plus the reason. Shown only when `paused` |
| Service health | one compact row: `All services OK` muted, or `<label> degraded/offline` in amber or `destructive`. A tap expands the list of `label · status · reason`. `unconfigured` services are muted |
| Sections | `Needs you`, `Running`, `Recent` headers, muted footnote style. An empty section is hidden |
| Run row line 1 | 6 pt dot, identifier in monospaced text, title truncated to one line |
| Run row line 2 | monospaced and muted: agent · host · elapsed (`12m`) or finished-ago (`3h ago`) · status |
| Colour | dot amber for needs-you, green for running and working, muted for idle and finished |
| Row tap | opens `pr_url` in Safari when one is set |
| Actions | trailing swipe and context menu, on running rows only: `Stop` (destructive) and `Hand over` |
| Confirm | `confirmationDialog`: "Stop HARN-1? The item is held in the Inbox and the same run resumes when the hold clears." / "Hand over HARN-1? This attempt ends and starts again on another host." |
| Result | one footnote line under the banner, success in muted text and failure as `InlineErrorLine`. It clears on the next reload |
| Empty | `ContentUnavailableView` "No runs in the last 24 hours" (or 7 days) |
| Refresh | pull to refresh. `ForegroundPoller` drives the loop |

**D11 [planner-decided, board waived] Projects views.**
- The list has `card` rows: title, plus the key in monospaced muted text. A tap pushes `ProjectDetailView` on the tab's `NavigationStack`.
- The detail lists epics. Each row has the key, the title, and a status capsule:
  - amber for `waiting_on_you`, `your_hands` and `blocked`;
  - green for `running` and `in_progress`;
  - muted for the rest.
- Closed epics sit in a collapsed `Closed (n)` section.
- Both views pull to refresh. Projects do not auto-poll; they change rarely.

**D12 [planner-decided, board waived] Settings sheet.** The title changes from "Server Pairing" to "Settings". Three sections follow the existing Connection section, shown only while paired:

| Section | Rows |
|---|---|
| Capabilities | `Auth required` Yes or No; `Terminal observe`, `Ready frame`, `Agent state` each `Supported` in green or `Not supported` in muted text. Read from `MobileSummary.capabilities` |
| Notifications | `Test Push Alert` button, 44 pt, with a progress view while sending; the D9 result line below it |
| Preferences | `Auto-refresh` picker (Off, 15 s, 30 s, 60 s); `Runs window` picker (24 hours, 7 days); footnote "Polling pauses in the background and slows in Low Power Mode." |

`Server version` and `Chat engine` stay in Connection.

**D13 [planner-decided, H3] App wiring.**
- `AppSession` owns one `AppPreferences(store: .standard)` and exposes it as `@Published` values. It passes credential changes to `RunsModel`, `ProjectsModel` and `PushTestModel`.
- Each view reads `@Environment(\.scenePhase)` and calls `poller.setActive`. `onAppear` and `onDisappear` call `setVisible`.
- The summary refresh in `ConductorMobileApp` stays: one read on launch and on wake.

**D14 [planner-decided, A2] Sideload script polish, per the ticket's "sideload script and README polish".**
- After a successful build the script prints the `.ipa` size and the next steps:
  - unsigned: "Import into SideStore, or re-sign with your own tools";
  - signed: "Install with Xcode › Devices or `DEVICE_ID=… ./scripts/build-sideload.sh --signed`".
- It also prints a reminder that free Apple ID signatures expire after 7 days.
- No build behaviour changes.

**D15 [A2] README.** It describes the Runs and Projects views, Stop and Hand over, the push test (`POST /api/v1/notifications/test`, ntfy or Discord set on the server), the preferences, the polling rules, and the 7-day re-sign for free Apple IDs.

## Visual Delta

No board image exists (waived by policy).
- **Surfaces:** `background` for lists, `card` for rows and the banner, `elevated` for the capsule fill and sheet controls. Same tokens as `App/Theme.swift:4-15`.
- **Shared parts:** `Theme`, `InlineErrorLine`, `MetricRow` (`style: .plain` in Settings), native `Picker`, `confirmationDialog`, `ContentUnavailableView`, and 44 pt touch targets.
- **Removed:** `RunsPanel`, and the Runs entry in `PlaceholderList` with its "not in this build" line.

The repo has no render recipe, and the build hosts have no simulator. The last phase compares the views with D10 to D12 by reading the code. The pull request says that no render was made. HARN-4700 5.3 does the same.

## Reuse

| Found (search: `RunsPanel`, `sendTestNotification`, `makeRequest`, `UserDefaults`, `scenePhase`, `ServerGatedContent`, `MetricRow`, `decodeIfPresent`) | Use |
|---|---|
| `ConductorAPIClient.makeRequest`, `perform`, `percentEncodedSegment`, `errorInfo` | extended with query items; the rest as it is |
| `createTerminal` body encoding | refactored into `postJSON`, same behaviour |
| `sendTestNotification`, `NotificationTestResult` | as they are, now called by `PushTestCore` |
| `AppSessionCore` state pattern and `message(for:)` | pattern copied, text reused |
| `MobileSummary.capabilities` and `MobileCapabilities` tolerant decoding | read as they are; decoding pattern copied |
| `ServerGate` / `PlaceholderList` (HARN-4700) | Runs removed from `PlaceholderList` |
| `RunsPanel`, `countText`, `countColor` | `RunsPanel` deleted; the helpers stay for other tabs |
| `Theme`, `InlineErrorLine`, `MetricRow` | as they are |
| HARN-4700 inbox 5 s polling (App model) | left as it is; see Non-Goals |
| `StubTransport`, `ControlledTransport`, `jsonResponse` | reused in tests |
| Sibling views | Runs rows and Session Inbox rows share the dot + two-line layout. Not extracted: the inbox row is not on `main` yet. A shared row is a later clean-up |

## Tests

Unit tests only, in `ConductorCore`. No integration test is needed: every new behaviour is in the core and runs against `StubTransport`, `ControlledTransport`, a fake clock and an in-memory preference store. The SwiftUI views get no test, because this repo's CI only builds them.

The tests extend the existing files first: `ModelDecodingTests` for the models, and `ConductorAPIClientTests.testEachEndpointSendsDocumentedRequestAndDecodesAnswer` for the requests. New test files are added only for the new cores and the poller.

## Size

About 29 files, under the 40-file cap. The estimate is about 1,900 lines, under the split guideline.

## Risks / Trade-offs

- **R1** [`/api/v1/state` is a large body, and the phone uses four keys] -> It is read only with the Runs list, at most every 30 s, while the tab is visible. A slim mobile endpoint would need a backend ticket.
- **R2** [Hand-over is refused with 409 `not_placeable` for non-build runs, and the app cannot know which runs those are] -> The dialog then shows the server's message. The action is still offered.
- **R3** [Tracker list routes may change shape] -> Tolerant decoding (D2) keeps the list alive.
- **R4** [App code compiles only in CI on macOS] -> Keep the logic in the core, push early, and read the `xcodebuild` log.
- **R5** [This change touches `RootTabView.swift` and `ConductorAPIClient.swift` after HARN-4700] -> The build waits for HARN-4700 (declared `blocked_by`) and starts from its merged `main`.
- **R6** [Polling, Low Power Mode, swipe actions and the push test have no automated UI proof] -> The pull request lists them for the operator's first sideload.
