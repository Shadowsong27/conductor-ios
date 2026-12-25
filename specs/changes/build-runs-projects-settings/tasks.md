# Tasks: build-runs-projects-settings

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
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — ConductorCore models, client, cores and tests; App Runs tab and Settings; script and README |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the wire contracts only; every endpoint already exists |
<!-- opsx:repos-table:end -->


## 1. Core models and client

<!-- opsx:phase-summary:1:begin -->
**Goal**: Give the app typed, forward-compatible access to runs, state, projects and the run actions.
**Input**: `main` after HARN-4700 merges
**Output**: New models and six client calls
**Validation**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add `Models/LossyArray.swift`, `Models/RunModels.swift` (`RunsDocument`, `RunRow`, `RunNeedsInput`, `RunActivity`, `RunStopResult`, `RunHandOverResult`), `Models/DaemonStateSummary.swift` (`DaemonStateSummary`, `ServiceHealthEntry`, `ServiceHealthStatus`) and `Models/TrackerModels.swift` (`TrackerItem`, `TrackerItemList`, `TrackerItemStatus` with `isClosed`) with tolerant decoding (D2)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ModelDecodingTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: decode a `/api/v1/runs` body with one running row (every field set, `needs_input {count:2, reason:"permission_prompt"}`, `activity:"working"`, a six-digit-fraction `started_at`) and one finished row → `RunsDocument` with two `RunRow`s whose fields equal the JSON
    - TC2: decode run rows with missing optional fields, `activity:"sleeping"`, `needs_input` with an unknown reason, and one row without `issue_identifier` → the bad row is skipped; the others decode with nil fields, `activity == .unknown`, `needsInput` nil or unknown reason
    - TC3: decode a `/api/v1/state` body holding `paused:true`, `paused_reason`, `paused_at`, `service_health` with statuses `ok`, `degraded`, `offline`, `unconfigured`, `rebooting`, plus unrelated keys (`hosts`, `escalations`) → `DaemonStateSummary` with the four keys, `rebooting` maps to `.unknown`; a body without `service_health` → empty list, `paused` false
    - TC4: decode a tracker items list with statuses `running`, `done`, `waiting_on_you` and `brand_new`, and a `[TrackerItem]` projects body → statuses map to their cases and `brand_new` to `.unknown`; `isClosed` is true for exactly `done`, `cancelled`, `failed`, `split`, `closed`
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Extend `ConductorAPIClient`: `query` on `makeRequest`, a private `postJSON` used by `createTerminal`, and `runs`, `daemonState`, `projects`, `projectEpics`, `stopRun`, `handOverRun` (D3)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ConductorAPIClientTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: extend `testEachEndpointSendsDocumentedRequestAndDecodesAnswer` with `runs(window:.day, limit:100)`, `daemonState()`, `projects()`, `projectEpics(projectID:)`, `stopRun(identifier:)`, `handOverRun(identifier:)` → each request has the D3 method, path and query (`status=all&window=24h&limit=100`; `level=epic&limit=200&include_goal=false`), the actor and Bearer headers, and hand-over sends the JSON body `{"target_host":null,"reason":null}` with `Content-Type: application/json`; each answer decodes
    - TC2: `stopRun` / `handOverRun` with identifier `HARN 1/x` → the id is one percent-encoded path segment (extend `testStopTerminalEncodesIDAsSinglePathSegment`)
    - TC3: hand-over answers 409 `{detail:{code:"not_placeable", message:"this run cannot move to another host"}}`; stop answers 404 `{detail:"no live run for work item HARN-1"}`; push test answers 409 `{code:"notifications_not_configured"}` and 502 `{code:"webhook_failed", error:"HTTPError 500"}` → `ConductorAPIError.server` with that status, code and message (extend `testMapsAuthRateLimitValidationAndServerErrorBodies`)
    - TC4: `createTerminal` after the `postJSON` refactor → covered by `testEachEndpointSendsDocumentedRequestAndDecodesAnswer`
<!-- opsx:tdd:1.2:end -->

## 2. Core logic

<!-- opsx:phase-summary:2:begin -->
**Goal**: Put preferences, polling, sorting, actions and the push test in the testable core.
**Input**: Phase 1 models and client
**Output**: AppPreferences, ForegroundPoller, RunsCore, ProjectsCore, PushTestCore with tests
**Validation**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build (and swift test --package-path Packages/ConductorCore in CI)
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `Settings/AppPreferences.swift` with the `PreferenceStore` protocol, the `UserDefaults` conformance, `refresh.intervalSeconds` and `runs.window` (D7)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter AppPreferencesTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: set `refreshInterval` 15 and `runsWindow` `7d`, then read through a new `AppPreferences` on the same store → 15 and `7d`; set Off → reads Off
    - TC2: stored values outside their sets (`refresh.intervalSeconds` = 45, `runs.window` = `30d`) → read as 30 and `24h`
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add `Refresh/ForegroundPoller.swift` with `PollClock`, active and visible gating, wake refresh, the Low Power Mode doubling and no overlap (D6)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ForegroundPollerTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: active and visible with a 30 s interval on a fake clock → the action runs at once, then after 30 s and 60 s of clock time; in Low Power Mode → after 60 s and 120 s
    - TC2: `setActive(false)` or `setVisible(false)` while sleeping, then 120 s of clock time → no more runs; interval Off → only the wake run
    - TC3: becoming active again 10 s after the last run → one immediate run; becoming active 1 s after the last run → no immediate run
    - TC4: an action that is still running when the interval passes or a wake arrives → no second concurrent run; the next run starts after it finishes
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 Add `Runs/RunsCore.swift`: joint reload of runs and state, the three sections, stop and hand-over with in-flight guard and result texts (D4)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter RunsCoreTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: `reload()` with runs holding an escalated row, a `needs_input` row, two running rows and two finished rows → sections `needsYou` (oldest start first), `running` (newest start first), `recent` (newest finish first); state `paused` and `serviceHealth` set
    - TC2: runs succeed and `/state` fails (and the reverse) after a good load → the failed part keeps its last value, the other updates, one error line from `AppSessionCore.message(for:)`
    - TC3: credentials change while a reload is in flight (`ControlledTransport`) → the late answer is dropped and the lists are empty
    - TC4: `stop("HARN-1")` answers 200 → result text `Stopped HARN-1. The item is held in the Inbox.` and a reload request follows; `handOver("HARN-1")` answers 202 → `Handed HARN-1 over. It restarts on another host.`
    - TC5: action answers 404 → `HARN-1 has no live run any more.` and a reload; 409 with a message → that message; 500 → `AppSessionCore.message(for:)` text
    - TC6: a second `stop` or `handOver` for `HARN-1` while the first is in flight → only one POST is sent
<!-- opsx:tdd:2.3:end -->
- [x] 2.4 Add `Runs/ProjectsCore.swift`: projects by title, epics per project split into open by rank and closed (D5)
<!-- opsx:tdd:2.4:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ProjectsCoreTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: `reloadProjects()` with titles `Beta`, `alpha`, `Gamma` → ordered `alpha`, `Beta`, `Gamma`
    - TC2: `loadEpics(id)` with epics of ranks 3, 1, 2 where rank 2 is `done` and one is `cancelled` → open epics by rank, closed epics in `closed`; a failing load keeps the last epics and sets the error line
    - TC3: credentials change while epics load → the late answer is dropped
<!-- opsx:tdd:2.4:end -->
- [x] 2.5 Add `Settings/PushTestCore.swift` with the D9 states and texts
<!-- opsx:tdd:2.5:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter PushTestCoreTests
  - **Expected Output**: Exit code 0; every listed TC has a passing test
  - **Validation**: Zero failed tests; each new test fails when the change is reverted
  - **Test Cases (behaviours to cover):**
    - TC1: `send()` answers 200 `{sent:true, kind:"ntfy"}` → `.sent("ntfy")` with text `Test alert sent through ntfy.`
    - TC2: 409 `notifications_not_configured` → `.notConfigured` with the D9 text; 502 `webhook_failed` with `error` → `.failed` with `The webhook refused the alert: <error>.`; a transport failure → `AppSessionCore.message(for:)` text
    - TC3: a second `send()` while one is in flight → one POST only; changed credentials → state idle
<!-- opsx:tdd:2.5:end -->

## 3. App views

<!-- opsx:phase-summary:3:begin -->
**Goal**: Show runs, projects and the new Settings sections, driven by the cores.
**Input**: Phase 2 cores
**Output**: Runs tab with Runs and Projects; Settings with Capabilities, Notifications, Preferences
**Validation**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `App/Runs/RunsModels.swift`: `RunsModel`, `ProjectsModel` and `PushTestModel` as `ObservableObject` wrappers; wire them and `AppPreferences` through `AppSession` (D1, D13)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: ** BUILD SUCCEEDED ** in the macos-15 CI job
  - **Validation**: CI simulator build job is green; the core package tests still pass
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `RunsTabView` (segmented switch), `RunsListView` and `RunRowView` with the paused banner, service health, sections, confirmed swipe and menu actions, result line and empty state; poll with `ForegroundPoller` from `scenePhase`, appear and disappear (D6, D10, D13)
<!-- opsx:tdd:3.2:begin -->
  - **Input**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: ** BUILD SUCCEEDED ** in the macos-15 CI job
  - **Validation**: CI simulator build job is green; the core package tests still pass
  - **Note**: No unit test: the sorting, actions and polling are proven in 2.2 and 2.3; this task only renders them
<!-- opsx:tdd:3.2:end -->
- [x] 3.3 Add `ProjectsListView` and `ProjectDetailView` with status capsules and the collapsed Closed section (D11)
<!-- opsx:tdd:3.3:begin -->
  - **Input**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: ** BUILD SUCCEEDED ** in the macos-15 CI job
  - **Validation**: CI simulator build job is green; the core package tests still pass
<!-- opsx:tdd:3.3:end -->
- [x] 3.4 In `App/RootTabView.swift`, put `RunsTabView` in the Runs tab inside `ServerGate`, remove Runs from `PlaceholderList` and delete `RunsPanel` (D10)
<!-- opsx:tdd:3.4:begin -->
  - **Input**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: ** BUILD SUCCEEDED ** in the macos-15 CI job; `git grep RunsPanel` finds nothing
  - **Validation**: CI simulator build job is green; the core package tests still pass
<!-- opsx:tdd:3.4:end -->
- [x] 3.5 Extend `App/PairingSettingsSheet.swift`: title "Settings", and the Capabilities, Notifications and Preferences sections (D12)
<!-- opsx:tdd:3.5:begin -->
  - **Input**: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: ** BUILD SUCCEEDED ** in the macos-15 CI job
  - **Validation**: CI simulator build job is green; the core package tests still pass
<!-- opsx:tdd:3.5:end -->

## 4. Script, docs and evidence

<!-- opsx:phase-summary:4:begin -->
**Goal**: Make sideloading and the new features clear, and record UI evidence.
**Input**: Phases 1-3
**Output**: Polished script output, README, `## UI evidence` in the PR
**Validation**: CI sideload job green; README sections present; PR body has `## UI evidence`
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Make `scripts/build-sideload.sh` print the `.ipa` size, the next steps and the 7-day free Apple ID reminder after a build (D14)
<!-- opsx:tdd:4.1:begin -->
  - **Input**: bash -n scripts/build-sideload.sh && ./scripts/build-sideload.sh --help, then the CI sideload job (`./scripts/build-sideload.sh`)
  - **Expected Output**: Syntax check exits 0; the CI log ends with `Wrote build/ConductorMobile-unsigned.ipa`, the size line, the next steps and the 7-day reminder
  - **Validation**: CI sideload job green; build arguments unchanged in `git diff`
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Update `README.md` with the Runs and Projects views, the push test, the preferences, the polling rules and sideload upkeep (D15)
- [x] 4.3 Compare each view with D10, D11 and D12 by reading the code and fix differences; write `## UI evidence` in the pull request: no render was made and why, the differences kept, and the R6 list for the operator's first sideload
<!-- opsx:tdd:4.3:begin -->
  - **Input**: Read App/Runs/*.swift and App/PairingSettingsSheet.swift against design.md D10, D11, D12
  - **Expected Output**: Every table row of D10-D12 is present, or listed as a kept difference in `## UI evidence`
  - **Validation**: The pull request body has `## UI evidence` with the no-render reason and the R6 list
<!-- opsx:tdd:4.3:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-25
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 14 task(s)
- 26 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
