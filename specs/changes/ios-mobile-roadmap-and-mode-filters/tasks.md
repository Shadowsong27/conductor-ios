# Tasks: ios-mobile-roadmap-and-mode-filters

## Test rule for this change

Each TC is a behaviour that must hold: an entry point, an input and an observable result. A TC
does not ask for a new test function. Extend an existing test, or add a table case, before you
add a function. This change has unit tests only, and no integration test. A SwiftUI view,
fixture, CI or doc task has no TC; its Validation line is its proof.

Repository `Shadowsong27/conductor-ios`. Branch from `consolidation/HARN-5395-1` (it holds parts
1 and 2, @ `1859de9`) and open one pull request against it. Read `design.md` first.

Files (29, tests included). Core, under `Packages/ConductorCore/`:
- New: `Sources/ConductorCore/Runs/RoadmapRows.swift`,
  `Tests/ConductorCoreTests/RoadmapRowsTests.swift`.
- Changed: `Sources/ConductorCore/Models/RoadmapModels.swift`,
  `Sources/ConductorCore/Networking/ConductorAPIClient+EpicChat.swift`,
  `Sources/ConductorCore/Runs/ProjectsCore.swift`,
  `Sources/ConductorCore/Desk/TicketQuickViewCore.swift`,
  `Sources/ConductorCore/Settings/AppPreferences.swift`,
  `Tests/ConductorCoreTests/ModelDecodingTests.swift`,
  `Tests/ConductorCoreTests/ProjectsCoreTests.swift`,
  `Tests/ConductorCoreTests/AppPreferencesTests.swift`,
  `Tests/ConductorCoreTests/TicketQuickViewCoreTests.swift`.

App:
- New: `App/Runs/RoadmapView.swift`, `App/Runs/RoadmapEpicCard.swift`.
- Deleted: `App/Runs/ProjectsListView.swift`, `App/Runs/ProjectDetailView.swift`.
- Changed: `App/Runs/RunsTabView.swift`, `App/Runs/RunsModels.swift`,
  `App/Conductor/ConductorChatsView.swift`, `App/Epic/EpicCardRow.swift`, `App/Chips.swift`,
  `App/Desk/QuickViewSheet.swift`, `App/Desk/TicketQuickViewBody.swift`,
  `App/Epic/EpicChatView.swift`, `App/AppSession.swift`, `App/UIFixtures.swift`,
  `UITests/ScreenshotTests.swift`.

CI and docs: `.github/workflows/ci.yml`, `AGENTS.md`, `README.md`.

Swift and Xcode are not on the build hosts. `swift test`, the simulator build and the screenshot
job run in the PR's `macos-15` CI jobs (`ci.yml`); read their results with `gh pr checks`.

## 1. Core models, reads and preferences

- [x] 1.1 Add `RoadmapBlocker.viaBlockerId` (`via_blocker_id`) and `ProjectRoadmap` (`epics`,
  `unplaced`). Add `ConductorAPIClient.projectRoadmapDetail(projectID:includeClosed:)`, make
  `projectRoadmap` wrap it, and remove the private `RoadmapResponse` (design D4).
  TC: decoding a roadmap JSON with two epics, `unplaced` holding one valid and one malformed
  feature, and a feature blocker with `"via_blocker_id": "b1"` gives 2 epics, 1 unplaced feature
  and `viaBlockerId == "b1"`. Without `unplaced` it gives `unplaced == []`. Without
  `via_blocker_id`, or with `""`, it gives nil. Extend
  `testDecodesRoadmapEpicAutopilotBlockAndTrackerExtras` or add one case beside it in
  `ModelDecodingTests`.
- [x] 1.2 Add `AppPreferences.roadmapProjectIDKey` and `roadmapProjectID` (design D2).
  TC: a fresh `AppPreferences` over an in-memory store gives `roadmapProjectID == nil`. Setting
  `"p1"` reads `"p1"`, setting `"  "` reads nil, and setting nil reads nil. Extend
  `testStoresAndReadsIntervalAndWindow` in `AppPreferencesTests`.
- [x] 1.3 Add `ProjectsCore.selectedProject(in:storedID:)` (design D2).
  TC: projects [P-plane "A", P1 native "B", P2 native "C"] give: stored "p2" → P2; stored
  "gone" → P1; stored nil → P1. All-plane [P-plane] with nil gives P-plane, and [] gives nil. One
  table in `ProjectsCoreTests`.
- [x] 1.4 Add `ProjectsCore.loadRoadmap(projectID:)` with `roadmaps`, `roadmapErrors` and
  `loadingRoadmaps`, cleared with the epic state on a credential change. Forward them through
  `ProjectsModel` (design D4).
  TC: with stub routes for `/api/tracker/v1/projects/p1/roadmap` (one epic with feature `f1`)
  and `/api/tracker/v1/projects/p1/items` (two counted tasks with `parent_id` `f1`),
  `loadRoadmap("p1")` gives `roadmaps["p1"]` with 1 epic and `tasksByFeature["f1"]?.count == 2`.
  The recorded roadmap request has `include_closed=false`.
  TC: when the task route answers 500, `roadmaps["p1"]` holds the roadmap,
  `tasksByFeature == [:]` and `roadmapErrors["p1"] == nil`. When the roadmap route then answers
  500, `roadmapErrors["p1"]` is set and the earlier roadmap is kept.
  TC: a credential change while `loadRoadmap` is in flight drops its answer (`roadmaps` stays
  empty). Add this as a case next to `testCredentialChangeDropsLateEpicOverviewAnswer`.

## 2. Core card rules

- [x] 2.1 Extract `TicketQuickViewCore.statusPill(status:outcome:)`, with `statusPill(for:)`
  calling it, and read `waiting_external` as Running (design D6).
  TC: `statusPill(for:)` of an item with status `waiting_external` gives Running / primary. Add
  one row to the existing `statusPill` table in `TicketQuickViewCoreTests`; the other rows must
  still pass.
- [x] 2.2 Add `RoadmapRows` (`openFeatures`, `finishedFeatures`, `blockerChips`,
  `featureStatus`, `taskStatus`, `runningCount`, `openUnplaced`, `tasksLabel`, `doneLabel`) in
  `Runs/RoadmapRows.swift` (design D5).
  TC: an epic with features (`f1`, outcome nil), (`f2`, outcome "done"), (`f3`, outcome
  "cancelled") gives `openFeatures` [f1] and `finishedFeatures` [f2, f3], in that order.
  TC: `blockerChips` of a feature with blockers (b1 key "CND-1"), a duplicate of b1, (b2 key
  "CND-2" with `viaBlockerId` "b1"), (b3 key "CND-3" with `waitingTaskId` "t1") and (id
  "abcdef1234", no key) gives `["after CND-1", "after abcdef12"]`.
  TC: `runningCount` of a roadmap with epics whose features are (running, done) and (in_progress)
  and unplaced (waiting_external, outcome nil) and (running, outcome "done") gives 3.
  `openUnplaced` of the same roadmap gives only the first unplaced feature.
  TC: `tasksLabel(1) == "1 task"`, `tasksLabel(3) == "3 tasks"`, `doneLabel(2) == "✓ 2 done"`.
  These are the cases of the new `RoadmapRowsTests`.
  Filter chip counts, the All grouping with waiting epics first and "no cap" are covered by
  `EpicModeFilterTests.testChipCountsUseLiveRowsAndDecisionTotals`,
  `testAllGroupsByModeWaitingFirstAndDropsEmptySections`,
  `testFilteredChipsGiveOneUnlabelledSection` and `testAllKeepsEveryRowWithoutCap`.

## 3. Shared App primitives

- [x] 3.1 In `App/Chips.swift`, add `EpicFilterChipRow`, `InlineCountBadge` and `StatusPill`.
  Add `dot: Color? = nil` to `SectionHeaderLabel` and `ring: Color = Theme.sidebar` to
  `CornerCountBadge`. In `App/Epic/EpicCardRow.swift`, add `badgeText: String? = nil`. Use theme
  tokens only (design D6, D7, D11, Visual Delta).
  Validation: `grep -nE 'Color\((red|white|black)|#[0-9A-Fa-f]{6}|\.(red|orange|yellow|green|blue|gray)\b' App/Chips.swift App/Epic/EpicCardRow.swift App/Runs/RoadmapView.swift App/Runs/RoadmapEpicCard.swift App/Conductor/ConductorChatsView.swift`
  prints nothing, and the simulator build job is green.
- [x] 3.2 Make `TicketQuickViewBody.statusBadge` use `StatusPill`. Change `QuickViewSheet` from
  `route:` to `inboxKey: String`, with `EpicChatView` passing `route.displayKey` (design D6, D10).
  Validation: the `epic-inbox-sheet` screenshot still shows "CND-4897 · 3 waiting", and
  `epic-ticket-quickview` shows "Needs you" in the amber tinted pill.

## 4. Mobile Roadmap

- [x] 4.1 Add `AppSession.roadmapProjectID` (`@Published`, `didSet` writes preferences, `init`
  loads it). In `RunsTabView`, rename the segment to `Roadmap` and build
  `RoadmapView(model:credentials:transport:)` with `.id(credentials)` (design D1, D2).
  Validation: simulator build job green.
- [x] 4.2 Add `App/Runs/RoadmapView.swift`. It has the switcher `Menu` pill and the running badge
  as its own toolbar items, the chip row, the grouped `LazyVStack` of cards, Unplaced / Intake
  under All, the empty, loading and error states, and the Plane epic-list branch moved from
  `ProjectDetailView`. It owns `@StateObject QuickViewModel`, presents `QuickViewSheet` on taps,
  refreshes and loads by selected project, and flushes on background. Delete
  `ProjectsListView.swift` and `ProjectDetailView.swift` (design D1, D2, D3, D7, D9, D10).
  Validation: the `roadmap` screenshot (task 6.1) shows the "CND ▾" pill, "N running", the five
  chips with counts, the AUTOPILOT / STANDARD / PAUSED headers and "UNPLACED / INTAKE".
- [x] 4.3 Add `App/Runs/RoadmapEpicCard.swift`. It has the header with done/counted, the mode
  pill, the running text, the Chat button with the card-ring corner badge, the open feature rows
  with `StatusPill`, blocker chips and the tasks toggle, the expanded task stack, and the done
  footer. Every row tap goes to the Quick-View callback (design D8).
  Validation: the `roadmap-tasks` screenshot shows CND-4912's three task rows under a 2 pt rule,
  "after CND-4910" on CND-4911, and the badge "3" on CND-4897's Chat button.

## 5. Conductor tab

- [x] 5.1 In `ConductorChatsView`, pin `EpicFilterChipRow` above the list. Draw the epic part
  from `EpicModeFilter.sections` with dot headers, and remove `visibleEpics`, `showAllEpics`,
  `showAllRow` and the "Epic Chats · N open" header. Pass `badgeText`, `mode: nil` and
  `showsChevron: badgeText == nil` to `EpicCardRow`. Show the Conductor and Decision chat
  sections only under All. Own `@StateObject QuickViewModel` for counts, refreshed with
  `model.load()` (design D3, D11).
  Validation: the `conductor` screenshot shows the chip row, AUTOPILOT / STANDARD / PAUSED
  headers, the amber "3" on the CND-4897 row and the Conductor Chats section.
  `conductor-needs-you` shows only CND-4897 and no chat sections.

## 6. Fixtures, screenshots, CI and docs

- [ ] 6.1 Update `App/UIFixtures.swift` (design D12). Add the level-aware route lookup in
  `FixtureTransport.send`, keyed and titled epic-1 features (keep 2 running and 8 done) with
  `CND-4911` waiting with blockers and `CND-4912` with 3 tasks, the paused `epic-3` / `CND-4300`,
  `unplaced` with `CND-5241`, the `?level=task` route and one task by-key route. Then grep
  `UITests/ScreenshotTests.swift` for every epic-1 count or line it asserts (for example
  `"in_progress · 2 running"`, reply and done text) and keep or update each one.
  Update `ScreenshotTests`: after `conductor`, capture `conductor-needs-you`. Replace the
  Runs → Projects flow with Roadmap → `roadmap` → expand CND-4912 → `roadmap-tasks` → open a
  task's Quick-View and assert its key → dismiss → Chat on CND-4970 → `epic-chat-live`.
  Validation: the `ui-evidence` job is green, and the artifact holds `notion-light-` and
  `catppuccin-frappe-` versions of `roadmap`, `roadmap-tasks`, `conductor` and
  `conductor-needs-you`.
- [ ] 6.2 In `ci.yml`, replace `project-epics` with `roadmap roadmap-tasks` in the screen loop,
  add `conductor-needs-you`, and change "of 61" to "of 65". Change 61 to 65 in `AGENTS.md`.
  Rewrite the README "Runs & Projects tab" section as "Runs & Roadmap" (switcher with memory,
  chips, cards, tasks, done footer, Unplaced / Intake, Quick-View taps) (design D12).
  Validation: `grep -c 'roadmap roadmap-tasks\|conductor-needs-you\|of 65' .github/workflows/ci.yml`
  prints 3 or more; `grep -c 'project-epics' .github/workflows/ci.yml UITests/ScreenshotTests.swift`
  prints 0 for both; `grep -c '65 named PNG\|all 65 PNG' AGENTS.md` prints 2;
  `grep -c 'Runs & Roadmap' README.md` prints 1.

## 7. Verify

- [ ] 7.1 Run `swift test --package-path Packages/ConductorCore` through the PR's CI unit job,
  and run the unsigned simulator build job. Both must be green.
  Validation: `gh pr checks <pr>` shows the unit and build jobs passing.
- [ ] 7.2 Render and compare. Download `ios-simulator-screenshots` from the PR. Open
  `docs/design/ios-roadmap-and-decision-badge-preview.html` on screen 1 (Mobile Roadmap) and
  screen 3 (Conductor), in notion-light and catppuccin-frappe. Compare `roadmap`, `roadmap-tasks`,
  `conductor` and `conductor-needs-you` (both themes) against the board's nav bar, chip row,
  section headers, epic card, feature rows, task stack, done footer, Unplaced / Intake and
  Conductor rows. Fix each mismatch, or list it as a kept difference (design K1-K3 plus any new
  one). Confirm the 5-tab bar and 1 px borders are unchanged. Write `## UI evidence` in the PR
  body with the artifact link and that list.
  Validation: the PR body has `## UI evidence` naming all 8 PNG files and the kept differences.
