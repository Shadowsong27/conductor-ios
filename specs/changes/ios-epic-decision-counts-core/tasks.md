# Tasks: ios-epic-decision-counts-core

## Test rule for this change

A TC names a behaviour that must hold: an entry point, an input and an observable result. It is
not a request for a new test function. Extend an existing test before adding one; a doc task gets
no test, its proof is its Validation line. Unit tests only; no integration test.

Repository `Shadowsong27/conductor-ios`, branch from `consolidation/HARN-5395-1`, one pull request
against it. Read `design.md` first.

Files (16, tests included). New: `Sources/ConductorCore/Desk/EpicDecisionCounts.swift`,
`Sources/ConductorCore/Desk/QuickViewCore.swift`, `Sources/ConductorCore/Runs/EpicModeFilter.swift`,
`Tests/ConductorCoreTests/EpicDecisionCountsTests.swift`,
`Tests/ConductorCoreTests/EpicModeFilterTests.swift`,
`Tests/ConductorCoreTests/QuickViewCoreTests.swift`,
`docs/design/ios-roadmap-and-decision-badge-preview.html`. Changed:
`Sources/ConductorCore/Models/DeskModels.swift`, `Sources/ConductorCore/Models/RoadmapModels.swift`,
`Sources/ConductorCore/Networking/ConductorAPIClient.swift`,
`Sources/ConductorCore/Networking/ConductorAPIClient+EpicChat.swift`,
`Sources/ConductorCore/Desk/DeskCore.swift`, `Sources/ConductorCore/Chat/EpicChatsListCore.swift`,
`Tests/ConductorCoreTests/ModelDecodingTests.swift`,
`Tests/ConductorCoreTests/ConductorAPIClientTests.swift`, `AGENTS.md`. Source paths are under
`Packages/ConductorCore/`.

## 1. Board copy

- [ ] 1.1 Copy `docs/design/ios-roadmap-and-decision-badge-preview.html` from commit
  `17f628d9d57b355b44f06d8e3596c1104ed1394b` into `docs/design/`, replacing only the sample text
  `on dev-devmachine.` with `on execution hosts.` (design D9), and add the file to the
  approved-board list in `AGENTS.md`.
  Validation: `git show 17f628d9d57b355b44f06d8e3596c1104ed1394b:docs/design/ios-roadmap-and-decision-badge-preview.html | diff - docs/design/ios-roadmap-and-decision-badge-preview.html`
  shows only that one line; `grep -ciE 'dev-devmachine|devmachine' docs/design/ios-roadmap-and-decision-badge-preview.html` prints 0.

## 2. Desk models and reads

- [ ] 2.1 Add `DeskEpicRef` and `DeskDecision.epic` (lenient, trailing defaulted init parameter),
  `DeskForegroundList`, and `ConductorAPIClient.deskForeground()` reading
  `GET /api/v1/conductor/desk/foreground` (design D3).
  TC: decoding a Desk decision JSON with `"epic": {"id": "e1", "key": "HARN-1", "title": "Epic"}`
  gives `epic?.id == "e1"`; with `"epic": null` or `{"id": "e1"}` (no title) gives `epic == nil`
  (extend `testDecodesDeskDecisionListFixture`).
  TC: `deskForeground()` on a `StubTransport` answering `{"foreground": [<row with card_kind
  "foreground">]}` returns one row with `cardKind == "foreground"` and requests path
  `/api/v1/conductor/desk/foreground`; a body with a row missing `id` throws.
- [ ] 2.2 Refactor `DeskCore`: `initialPick(for:)` and `isAlreadyAnswered(_:)` become module
  statics, add `public static func answerBody(decision:draft:)` and make
  `answerBody(for:)` call it (design D8).
  TC: covered by `DeskCoreTests.testAnswerBodyCombinesWordsAndPickOrReturnsNil`,
  `testDraftSeedsRecommendationOnlyWhenOptionExists` and
  `testAnswerAlreadyAnsweredRemovesDecision` (unchanged and green).

## 3. Epic human-decision counts

- [ ] 3.1 Add `EpicDecisionCounts` (`rows`, `counts`, `badgeText`, `waitingText`) in
  `Desk/EpicDecisionCounts.swift` (design D1, D2).
  TC: `EpicDecisionCounts.counts(decisions:foreground:)` for (a) no rows gives `[:]`; (b) one
  decision on epic `e1` gives `["e1": 1]`; (c) decisions `d1`, `d2` (approval card) on `e1`, `d3`
  on `e2`, a row with no epic, and foreground `d1` (duplicate id) plus `f1` (foreground card) on
  `e1` gives `["e1": 3, "e2": 1]`; (d) 120 distinct rows on `e1` gives `["e1": 120]`. One
  table-driven test.
  TC: `EpicDecisionCounts.rows(decisions:foreground:epicId: "e1")` for input (c) returns ids
  `[d1, d2, f1]` in that order.
  TC: `badgeText` of 0 is `nil`, 1 is `"1"`, 99 is `"99"`, 100 is `"99+"`, 120 is `"99+"`.
- [ ] 3.2 Add `EpicDecisionCountStore` in the same file: parallel `refresh()`, `count(for:)`,
  `badgeText(for:)`, `rows(for:)`, `total`, `hide` / `unhide` (design D4).
  TC: `refresh()` with a `StubTransport` answering the decisions read (`d1` on `e1`, `d2` on `e2`)
  and the foreground read (`f1` on `e1`) gives `count(for: "e1") == 2`, `total == 3`, `hasLoaded`,
  and the transport recorded both paths.
  TC: a second `refresh()` whose foreground read answers 500 keeps the counts of the first and
  sets `error`; a first `refresh()` whose foreground read fails leaves `counts` empty
  (`badgeText(for: "e1") == nil`).
  TC: after a loaded store, `hide(decisionId: "d1")` gives `count(for: "e1") == 1` and
  `rows(for: "e1")` without `d1`; a `refresh()` that still returns `d1` keeps it hidden;
  `unhide(decisionId: "d1")` gives 2 again.

## 4. Mode and attention filter

- [ ] 4.1 Add `Runs/EpicModeFilter.swift`: `EpicAttentionFilter`, `EpicFilterRow` (conformances
  for `RoadmapEpic` and `EpicChatRow`), `EpicMode.sectionRank`, `EpicModeFilter.chipCounts`,
  `filter`, `sections`; make `EpicChatsListCore` use `EpicMode.sectionRank` (design D5).
  TC: for rows A1 (autopilot, 0 waiting), A2 (autopilot, 3), S1 (standard, 1), S2 (standard, 0),
  P1 (paused, 0) in that input order, `chipCounts` gives all 5, needsYou 4, autopilot 2,
  standard 2, paused 1.
  TC: `sections(filter: .all)` gives sections `[autopilot: [A2, A1], standard: [S1, S2],
  paused: [P1]]`; with no paused rows the paused section is absent.
  TC: `sections(filter: .needsYou)` gives one section `[A2, S1]`; `.paused` gives `[P1]`.
  TC: 12 standard rows with 0 waiting give one All section holding all 12 in input order (no cap).
  TC: covered by `EpicChatsListCoreTests.testTC1LoadReadsNativeProjectsRoadmapsAndOrdersRows`
  (list order unchanged after the `sectionRank` swap).

## 5. Roadmap features and tasks

- [ ] 5.1 Extend `RoadmapModels.swift`: `RoadmapBlocker`, `RoadmapFeature.blockers` /
  `tasksClosed` / `blockedTasks`, `RoadmapTask`, `RoadmapTaskPage`, `RoadmapTaskCount`,
  `RoadmapTasks.byFeature` / `counts` (design D6).
  TC: decoding a roadmap epic whose feature has `"blockers": [{"id": "b1", "key": "HARN-9",
  "title": "Dep", "status": "running", "open_gate": true, "waiting_task_key": "HARN-12"}, 7]`,
  `"tasks_closed": true`, `"blocked_tasks": 2` gives one blocker with `openGate`,
  `waitingTaskKey == "HARN-12"`, `tasksClosed`, `blockedTasks == 2`; a feature without those keys
  gives `[]`, `false`, `0` (extend `testDecodesRoadmapEpicAutopilotBlockAndTrackerExtras`).
  TC: tasks of feature `f1` — t1 (rank 2, outcome done), t2 (rank 1, status
  awaiting_consolidation), t3 (rank 3, open), t4 (outcome cancelled) — and t5 with no parent give
  `RoadmapTasks.byFeature` `["f1": [t2, t1, t3]]` and `RoadmapTasks.counts`
  `["f1": RoadmapTaskCount(done: 2, total: 3)]`.
- [ ] 5.2 Add `ConductorAPIClient.projectTasks(projectID:)` with paging in
  `ConductorAPIClient+EpicChat.swift` (design D6).
  TC: a `StubTransport` answering page 1 (`total: 3`, two items) then page 2 (one item) returns
  3 tasks, and the second request has `offset=2`, `level=task`, `limit=1000`.
  TC: a first page with `total: 5` and `items: []` returns `[]` after one request.

## 6. Quick-View state

- [ ] 6.1 Add `Desk/QuickViewCore.swift`: `QuickViewEntry`, `QuickViewTicket`, stack operations,
  desk draft, deferred `send`, `undo`, `flush`, `onAnswered`, `undoWindow = 5` (design D7). Tests
  use a manual `PollClock` whose `sleep` resumes when the test advances it.
  TC: `open(.inbox("e1"))`, `drill(.desk("d1"))`, `drill(.desk("d1"))` gives a stack of 2 and
  `canGoBack`; `drill(.ticket(task t1))` then `back()` returns the top to `.desk("d1")`; `back()`
  at depth 1 keeps the stack; `close()` empties it.
  TC: with a loaded store (`d1` on `e1`, recommended option `o1`), entering `.desk("d1")` seeds
  `picked == "o1"`; `send()` records no POST, sets `pending` with `expiresAt == now + 5`, and
  the store's `count(for: "e1")` drops by one; `undo()` clears `pending`, restores the count and
  the draft's pick, and no POST was ever sent.
  TC: after `send()`, advancing the clock past 5 s sends one
  `POST /api/v1/conductor/desk/decisions/d1/answer` with `option_id` `o1`, bumps
  `answeredVersion`, and calls `onAnswered` once; `undo()` after that changes nothing.
  TC: a flush answered with 500 unhides `d1` (count restored) and sets `state.error`; a flush
  answered with 409 `group_answered` counts as answered (`onAnswered` called).
  TC: `send()` on `d1` then `send()` on `d2` posts `d1` at once and holds `d2` as `pending`.

## 7. Verification

- [ ] 7.1 Run the package tests and the simulator build in CI and record the result in the pull
  request body, with the counts of new unit test functions and added source lines.
  Validation: `swift test --package-path Packages/ConductorCore` and the unsigned
  `xcodebuild build -scheme ConductorMobile` step are green in the `ci.yml` `macos-15` job on the
  pull request (the eligible build hosts have no Swift toolchain); `ui-evidence` still writes 55
  PNG files.
