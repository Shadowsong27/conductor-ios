# Design: ios-mobile-roadmap-and-mode-filters

## Context

Evidence refs: `conductor-ios` `origin/consolidation/HARN-5395-1` @ `1859de9` (the PR base; it
holds parts 1 and 2, HARN-5396 and HARN-5397), `origin/main` @ `f20a924`; `agentic-conductor`
`origin/main` @ `7ea792395` (read only). Line numbers below are at those commits.

- Ticket done-when (HARN-5398): Runs → Roadmap upgrades Projects. It remembers the last viewed
  project, and the nav bar has a compact project switcher pill (e.g. HARN) with the active
  running count. Filter chips All, Needs you, Autopilot, Standard and Paused have live counts. All
  groups Autopilot → Standard → Paused with waiting epics first. Epic cards show key, title,
  done/total, mode pill, running count and a Chat button with an amber corner badge. Open
  features are inline with status pills, "after KEY" blocker chips and a tappable "N tasks"
  toggle that expands the tasks. A done footer collapses. Unplaced / Intake sits at the bottom. A
  tap on an Epic, Feature or Task row opens the Ticket Quick-View. `ConductorChatsView` gets the
  same chips and mode grouping, waiting epics first, amber badges and no 8-item cap. The 5-tab
  bar, theme tokens and 1 px borders are kept. Light and Dark Simulator screenshots of the
  Roadmap (filters, expanded tasks, badges) and the Conductor list (filters, grouped sections).
- Approved board (binds; epic policy `ui_design_board: required`, and the board exists): the copy
  `docs/design/ios-roadmap-and-decision-badge-preview.html` on the PR base. It came from branch
  `docs/ios-roadmap-and-decision-badge-board`, commit `17f628d9d57b355b44f06d8e3596c1104ed1394b`,
  and differs only by the hostname line part 1 neutralized. Screen 1 "Mobile Roadmap": markup
  659-678, `renderFilterChips` 965-981, `statusPillHtml` 1009-1013, `roadmapCardHtml` 1015-1088,
  `renderGroupedSections` 1090-1110, `renderRoadmap` 1112-1124, `toggleProject` 1430-1435.
  Screen 3 "Conductor": markup 724-734, `condRowHtml` 1126-1143, `renderConductor` 1145-1159.
  Styles 128-370.
- Web parity: `frontend/src/components/roadmap/roadmap-mobile-list.tsx`. Its rules: open =
  unfinished features; blocker chips only for direct rows with no waiting task ("after REF");
  "N tasks" toggle with the aria label "Show/Hide the N tasks of KEY"; "✓ N done" footer;
  `done/counted` progress. Also `frontend/src/lib/roadmap-lane-build.ts:42` (`featureState`:
  finished = outcome set) and `:297-309` (blockers deduped by id, `via_blocker_id` marks a chain
  row), and `frontend/src/lib/roadmap-parse.ts:100,186,462` (`via_blocker_id`, `unplaced`).
- Part 1 core: `Runs/EpicModeFilter.swift` (`EpicAttentionFilter`, `EpicFilterRow` for
  `RoadmapEpic` and `EpicChatRow`, `chipCounts`, `sections`), `Desk/EpicDecisionCounts.swift`
  (`EpicDecisionCountStore`, `badgeText`, `waitingText`), `Models/RoadmapModels.swift`
  (`RoadmapFeature.blockers`, `RoadmapTask`, `RoadmapTasks.byFeature`), and
  `ConductorAPIClient.projectTasks` (`ConductorAPIClient+EpicChat.swift:279`).
- Part 2 App: `App/Desk/QuickViewModel.swift` (store + `QuickViewCore` + `TicketQuickViewCore`),
  `App/Desk/QuickViewSheet.swift` (takes `route: EpicChatRoute` only for the Inbox header key),
  `TicketQuickViewBody.swift:109-139` (status pill: one accent capsule for every tone),
  `App/Chips.swift` (`SourceBadge`, `SectionHeaderLabel`, `CompactButton`, `CornerCountBadge` with
  a fixed `Theme.sidebar` ring), and `AppSession.deskRequest` (Desk deep-link).
- iOS today: `App/Runs/RunsTabView.swift` (segments `Runs` and `Projects`),
  `ProjectsListView.swift`, `ProjectDetailView.swift` (epic rows; a Plane project has no epic
  chat, `supportsEpicChat` line 22), `App/Runs/RunsModels.swift` (`ProjectsModel`),
  `Runs/ProjectsCore.swift` (credential and generation guards per read),
  `Settings/AppPreferences.swift` (`runsWindow` stored-string pattern),
  `App/AppSession.swift:28-35` (`runsWindow` `@Published` writes preferences),
  `App/Conductor/ConductorChatsView.swift` (8-row cap 99-104, "Show all" row 177-191, row
  178-240), `App/Epic/EpicCardRow.swift`, `App/UIFixtures.swift` (`FixtureTransport` matches on
  the path only, line 16), `UITests/ScreenshotTests.swift` (Runs → Projects flow 559-590),
  and `.github/workflows/ci.yml:257,268` (screen list, "of 61").

## Goals / Non-Goals

Goals: every HARN-5398 done-when item; the core additions those screens need, with unit tests;
Light (notion-light) and Dark (catppuccin-frappe) screenshots.

Non-Goals: changing the epic mode from a Roadmap card; favourites; a Brief button on the card;
Hide Proposed / Hide Later; intake child cards inside a task list; editing tickets; a decision
badge on the Desk tab (it keeps `MobileSummary`); a Roadmap for closed epics (`include_closed`
stays false, as the Projects detail read did for overviews).

## Decisions

### D1 — Runs → Roadmap replaces Projects (A, per the board sub-strip and the ticket)

The second segment of `RunsTabView.Page` becomes `case roadmap = "Roadmap"` (board line 672:
`Runs | Roadmap`). That page is the new `App/Runs/RoadmapView.swift`.
`ProjectsListView.swift` and `ProjectDetailView.swift` are deleted: the project switcher (D2)
replaces the list, and the Roadmap replaces the detail. A Plane project (`tracker == "plane"`)
has no roadmap or epic chat (`ProjectDetailView.supportsEpicChat`). For it, `RoadmapView` keeps
the old Plane view: the open epics from `ProjectsCore.loadEpics` as plain rows (the
`epicRow`/`statusCapsule` look moves from `ProjectDetailView` into `RoadmapView`), with the
"Closed (N)" toggle and no chips. The Plane case keeps what exists today and adds no scope.

`RunsTabView` builds `RoadmapView(model: session.projectsModel, credentials:, transport:)` only
when `session.credentials` is set, with `.id(credentials)`, as the Desk and Conductor tabs do
(`RootTabView.swift:105-145`).

### D2 — Project memory and switcher [planner-decided, H3]

The ticket comment allows this: "project-memory storage follows existing AppPreferences pattern
(A1), planner decides (per intake-policy-HARN E9)".

- Core: `AppPreferences.roadmapProjectIDKey = "roadmap.projectId"` and
  `public var roadmapProjectID: String?`. Get returns the stored string trimmed, and nil when it is
  missing or empty. Set writes the value, and nil removes it. This copies `runsWindow`.
- Core: `ProjectsCore.selectedProject(in projects: [TrackerItem], storedID: String?) ->
  TrackerItem?` (static, pure). It returns the project whose id is `storedID` when it is in the
  list. Otherwise it returns the first project with `tracker != "plane"` in the sorted list, then
  the first project, and nil when the list is empty. A stored id from another server misses and
  falls back, so no reset is needed on a server change.
- App: `AppSession` gains `@Published var roadmapProjectID: String?`. Its `didSet` writes
  `preferences.roadmapProjectID`, and `init` loads it (the `runsWindow` pattern,
  `AppSession.swift:28-35`). Choosing a project in the switcher sets it.
- Switcher pill (`.topBarLeading` toolbar item, added by `RoadmapView` itself, so it appears only
  on the Roadmap segment): board `.proj-switcher`. It is 30 pt high, padding 0/10, radius
  `Theme.controlCornerRadius`, `Theme.card` fill and a 1 px `Theme.border` stroke. It holds the
  key in 13 pt semibold mono `Theme.primary`, then `chevron.down` at 9 pt in
  `Theme.mutedForeground`, inside a 44 pt tap frame. It is a SwiftUI `Menu` with one `Button` per
  project ("KEY · Title", a checkmark on the current one). The project name is left out: the
  ticket asks for a compact pill ("e.g. HARN"), and the nav bar keeps its "Runs" title (kept
  difference K1).
- Running badge (`.topBarTrailing`): board `.inline-run-badge`, "N running", with N from
  `RoadmapRows.runningCount` (D5). It is hidden at 0 (muted healthy zero, AGENTS.md).

Rejected: a full project list screen in front of the Roadmap (the board has none; it costs a tap
on every visit); storing the project key instead of the id (keys can be renamed, ids cannot);
keeping the switcher state in `ProjectsCore` (the preference is app state like `runsWindow`).

### D3 — One `QuickViewModel` per screen, reused for counts [planner-decided, H3]

`RoadmapView` and `ConductorChatsView` each hold a `@StateObject QuickViewModel(client:)`, the
part 2 D2 pattern. Both read `quickView.counts.counts` (the store's per-epic counts) for chips,
badges and ordering. `RoadmapView` also presents `QuickViewSheet` with it. The Conductor tab never
opens the sheet; it uses the model for counts alone. The model is refreshed on `.task`, on scene
`.active`, on pull to refresh, and on Roadmap project change. On the Roadmap `afterAnswer` is
`session.refreshSummary()`, and scene `.background` flushes a held answer, as on Epic Chat.

Rejected: one app-wide store on `AppSession`. It would need a credentials-change rebuild and a
refactor of `EpicChatView` (part 2 already shipped its own model), and it would change three
screens to save one parallel read pair on tab switch. Rejected: a new counts-only
`ObservableObject` (it duplicates the store wiring that `QuickViewModel` already has).

### D4 — Roadmap read: roadmap + `unplaced` + tasks in `ProjectsCore` (A2, extends an existing core, per agent-practices DR3)

- `Models/RoadmapModels.swift`: `RoadmapBlocker` gains `viaBlockerId: String?`
  (`via_blocker_id`, lenient trimmed, a defaulted init parameter). New
  `public struct ProjectRoadmap: Decodable, Equatable, Sendable { epics: [RoadmapEpic]; unplaced:
  [RoadmapFeature] }`. Both arrays are failable-element and missing reads `[]`, as the private
  `RoadmapResponse` decodes `epics` today.
- `ConductorAPIClient+EpicChat.swift`: new `projectRoadmapDetail(projectID:includeClosed:) ->
  ProjectRoadmap` on the same path and query. `projectRoadmap` returns
  `projectRoadmapDetail(...).epics`, and the private `RoadmapResponse` is removed, so there is
  one decoder.
- `ProjectsCore`: `public struct Roadmap: Equatable, Sendable { roadmap: ProjectRoadmap;
  tasksByFeature: [String: [RoadmapTask]] }`. `State` gains `roadmaps: [String: Roadmap]`,
  `roadmapErrors: [String: String]` and `loadingRoadmaps: Set<String>`. They are cleared
  wherever `epics`/`epicErrors` are cleared today (no-credentials path, credential mismatch,
  `credentialsChanged`, `applyCredentials`).
- `loadRoadmap(projectID:) async` copies `loadEpicOverviews`: load credentials, a per-project
  `roadmapGenerations` counter, then the reads, then the credential re-check and generation guard.
  The two reads run in parallel (`async let` on `projectRoadmapDetail(includeClosed: false)` and
  `projectTasks`, each caught into a result).
  - Roadmap success: store `Roadmap(roadmap:, tasksByFeature: RoadmapTasks.byFeature(tasks))` and
    clear the error.
  - Tasks failure with roadmap success: store the roadmap and keep the earlier `tasksByFeature`
    of that project (empty on the first load), with no error. The task toggles then hide, and the
    cards still draw.
  - Roadmap failure: set `roadmapErrors[projectID]` and keep the last `Roadmap`.
  - Cancellation: change nothing but `loadingRoadmaps`.
- `ProjectsModel` publishes `roadmaps`, `roadmapErrors` and `loadingRoadmaps`, and forwards
  `loadRoadmap`.

Rejected: a new `RoadmapCore` class (it would copy the credential and generation code that
`ProjectsCore` already has for the same project-scoped reads); reading tasks per feature (part 1
D6); failing the whole Roadmap when only tasks fail (the cards are the main content).

### D5 — `RoadmapRows`: pure card rules (A, copies Web `roadmap-mobile-list.tsx` and the board)

New `Runs/RoadmapRows.swift`, `public enum RoadmapRows`:

- `openFeatures(_ epic: RoadmapEpic) -> [RoadmapFeature]`: `outcome == nil`, server order (Web
  `!feature.state.finished`). `finishedFeatures(_:)`: `outcome != nil`, server order.
- `blockerChips(_ feature: RoadmapFeature) -> [String]`: blockers deduped by id (first kept),
  then only rows with `viaBlockerId == nil` and `waitingTaskId == nil`. Each label is
  `"after \(key ?? String(id.prefix(8)))"` (Web `after ${blocker.ref}`, `itemRefOf`).
- `featureStatus(_:)` / `taskStatus(_:) -> TicketStatusPill`: these call
  `TicketQuickViewCore.statusPill(status: TrackerItemStatus(rawValue: status), outcome:)` (D6).
- `runningCount(_ roadmap: ProjectRoadmap) -> Int`: the sum of `epic.running` plus the unplaced
  features with `isRunning`. This is the nav badge number.
- `openUnplaced(_:) -> [RoadmapFeature]`: unplaced features with `outcome == nil`.
- `tasksLabel(_ count: Int) -> String`: "1 task" or "N tasks" (board `roadmapCardHtml`
  singular). `doneLabel(_:)`: "✓ N done".

### D6 — One status pill rule for tickets, features and tasks (A2, refactor inside one repository, per agent-practices DR3)

`TicketQuickViewCore.statusPill(for item: TicketItem)` keeps its signature and calls the new
`public static func statusPill(status: TrackerItemStatus, outcome: String?) -> TicketStatusPill`,
which holds the existing order. One case is added: `.unknown("waiting_external")` reads Running /
primary, because `RoadmapFeature.isRunning` counts it as running and the pill must agree with the
running count. The board's four states (Running, Needs you, Done, Planned) are a subset of this
rule. Blocked, Failed and Closed come from Web's closed and blocked states (part 2 D5).

App: a new `StatusPill(pill: TicketStatusPill)` in `Chips.swift` draws board `.status-pill`
(mono 10.5 semibold, capsule, padding 1/6). The tints by tone are:

| Tone | Fill | Text | Stroke |
|---|---|---|---|
| primary | `primary` at 14 % | `primary` | none |
| warning | `needsYou` at 15 % | `needsYou` | none |
| success | `success` at 14 % | `success` | none |
| destructive | `destructive` at 14 % | `destructive` | none |
| neutral | `background` | `mutedForeground` | 1 px `border` |

`TicketQuickViewBody.statusBadge` uses it in place of its private capsule, because the board's
ticket sheet uses the same `statusPillHtml`. A task dot (6 pt circle) uses the same tone colour,
with neutral at `mutedForeground` 50 % (board `.task-dot.plan`).

### D7 — Filter chips and grouped sections, shared by both screens (A2, shared UI primitive across sibling views)

New `EpicFilterChipRow` in `App/Chips.swift`, used by `RoadmapView` and `ConductorChatsView`
(board `renderFilterChips` is one function for both screens):

- Input: `selection: Binding<EpicAttentionFilter>` and `counts: [EpicAttentionFilter: Int]` from
  `EpicModeFilter.chipCounts`. It is a horizontal `ScrollView` with no indicators, an `HStack`
  with spacing 6 and padding 8/12/6, `Theme.background`, and a bottom rule of `border` at 60 %.
  It sits pinned above the scrolling list.
- Chip: 28 pt high, padding 0/10, capsule, `card` fill, 1 px `border`, 12 pt medium
  `mutedForeground`. A 6 pt dot comes first: none for All, `needsYou` for Needs you, `primary`
  for Autopilot, `success` for Standard, `mutedForeground` for Paused. The count is mono 10.5
  semibold `mutedForeground`. For Needs you it is bold `needsYou`. It is hidden at 0 (board
  `c.cnt > 0`).
- Active chip: `foreground` semibold text. The fill is `primary` at 16 % over `card` with a
  stroke of `primary` at 45 %. For Needs you the pair is `needsYou` 16 % / 48 %. For Standard it
  is `success` 16 % / 48 %. Each chip has a 44 pt tap height, the accessibility identifier
  `epic-filter-<rawValue>` and the accessibility label "<label>, <count>".
- Sections: `EpicModeFilter.sections(rows, filter:, decisionCounts:)`, from part 1. Under All each
  section header is `SectionHeaderLabel(title:count:dot:)`. `SectionHeaderLabel` gains an
  optional `dot: Color?` (7 pt circle before the title; board `.sec-hdr` + `.sec-dot`). The title
  is the mode name and the count is the row count. Under any other chip the list has no headers.
  An empty result shows a dashed `empty-card` "No epics match this filter." (board
  `renderGroupedSections`).

Filter state is a view `@State` that starts at `.all` and is not persisted [planner-decided,
H3]. The board resets on load and the ticket asks for no memory.

### D8 — Roadmap epic card (A, copies board `roadmapCardHtml`)

New `App/Runs/RoadmapEpicCard.swift`. The card has a `card` fill, a 1 px `border` and radius
`Theme.panelCornerRadius`.

- Top block (padding 10/12, spacing 8):
  - Header row, spacing 7: the key in mono 12 semibold, coloured by mode (`primary`, `success`
    or `mutedForeground`); the title in 13.5 semibold, one line; then `"\(epic.done)/\(epic.counted)"`
    in mono 11 muted (Web `laneProgress` done/counted). A tap on the key or title opens the
    epic's Ticket Quick-View (D10).
  - Actions row, spacing 6. First the mode pill (board `.mode-pill`): "Autopilot", "Standard" or
    "Paused" in mono 10.5 semibold. Autopilot and Standard use their tone at 14 % over `card`
    with a stroke at 35 %. Paused uses `background` with a `border` stroke. Then "N running" in
    mono 11 `success`, only when N > 0. On the right is the Chat button (board
    `.chat-launch-btn`): 28 pt high, padding 0/9, radius `controlCornerRadius`, `background`
    fill, 1 px `border`, `bubble.left` at 13 pt plus "Chat" in 12 semibold, inside a 44 pt tap
    frame. Its overlay is the `CornerCountBadge` with
    `EpicDecisionCounts.badgeText(count)`, offset (6, −6), with a ring of `Theme.card`.
    `CornerCountBadge` gains `ring: Color = Theme.sidebar`, so part 2 callers are unchanged.
    Accessibility label: "Chat" or "Chat, \(waitingText(n))". A tap pushes `EpicChatView` with
    `EpicChatRoute(id:key:title:mode:)` through `navigationDestination(item:)`, as
    `ProjectDetailView` did.
- Feature list (top rule `border`), one row per `RoadmapRows.openFeatures`. Rows have padding
  9/12, spacing 5 and a rule between them.
  - The key is mono 11 semibold `primary`, with a trailing `StatusPill(featureStatus)`.
  - The title is 13 medium `foreground`.
  - Foot (wrapping `HStack`, spacing 6): the `blockerChips` (mono 10.5 muted, `background` fill,
    1 px `border`, radius 4, padding 1/6) and, when the feature has tasks, the toggle at the
    trailing edge. The toggle reads `tasksLabel(n)` plus ▸ or ▾, in mono 10.5 semibold `primary`
    on `primary` at 12 %, radius 6, padding 2/7, with a 44 pt tap height. Its accessibility label
    is "Show the N tasks of KEY" or "Hide the N tasks of KEY" (Web aria label).
  - Tasks are `tasksByFeature[feature.id]`. When expanded they sit in a stack with a 2 pt
    `border` leading rule, padding-left 10 and spacing 4. Each task row has a dot, the key in mono
    10.5 muted, and the title in 12 pt on one line. It has a `background` fill, a 1 px `border`,
    radius 6 and padding 5/8. A tap opens the task's Quick-View.
  - A tap on the feature key or title opens the feature's Quick-View.
- Done footer (top rule, padding 7/12), drawn when `finishedFeatures` is not empty: "▸ ✓ N done"
  in 11.5 muted. Expanded, it lists task-row style rows (success dot, key, title), and a tap opens
  the feature Quick-View.
- Expansion state lives in `RoadmapView`: `@State expandedFeatures: Set<String>` and
  `@State expandedDone: Set<String>` [planner-decided, H3]. Everything starts collapsed. It is
  not persisted, and it resets on project change.

### D9 — Roadmap screen layout (A, copies board screen 1)

`RoadmapView` body:

1. `EpicFilterChipRow`, with counts over `roadmap.epics` and the store counts.
2. A `ScrollView` with a `LazyVStack` (spacing 9, padding 10/12/16, `Theme.background`) and
   `.refreshable`. It holds the grouped sections of epic cards (D7, D8). Under All it ends with
   "Unplaced / Intake" (a `SectionHeaderLabel` with the count) and one task-row style row per
   `openUnplaced` feature (dot, key, title, `card` fill). A tap opens the feature Quick-View. The
   board draws this section only under All.
3. States: no project shows `ContentUnavailableView` "No projects". A roadmap loading for the
   first time shows a `ProgressView`. `roadmapErrors` shows an `InlineErrorLine` above the list.
   A roadmap with no epics and no open unplaced features shows an `empty-card` "No open epics".

A `List` is rejected: a row with several buttons, a nested expanding stack and a corner overlay
misroutes taps in `List`. Board cards are plain stacked blocks.

Load: `.task(id: selectedProject?.id)` runs `model.loadRoadmap` (or `loadEpics` for Plane) and
`quickView.refresh()` in parallel. Projects load first, when `!hasLoadedProjects`. Pull to
refresh reloads the projects, the roadmap and the counts.

### D10 — Roadmap taps open the Ticket Quick-View (A, part 2 core, board `openEpicQV`/`openTicketQV`)

`RoadmapView` has `@State showingQuickView`. Its `.sheet(isPresented:onDismiss:)` presents
`QuickViewSheet(model: quickView, inboxKey: "", onOpenDesk:)`, and `onDismiss` calls
`quickView.close()`. A tap calls
`quickView.open(.ticket(QuickViewTicket(level:, id:, key:, title:)))` and sets
`showingQuickView = true`. The level is `.epic`, `.feature` or `.task` by row. Inside the sheet,
the part 2 stack handles crumbs, the linked decision and Back. `onOpenDesk` closes the sheet and
sets `session.deskRequest` (part 2 D8; `RootTabView` switches to the Desk tab).

`QuickViewSheet` changes `route: EpicChatRoute` to `inboxKey: String`. It used the route only for
`route.displayKey` in the Inbox header. `EpicChatView` passes `route.displayKey`. This is a
minimal refactor so a screen with no route can present the sheet.

### D11 — Conductor tab: chips, mode sections, badges, no cap (A, copies board screen 3)

`ConductorChatsView`:

- `EpicFilterChipRow` is pinned above the `List`, with counts over `model.epics.rows`.
  `@State epicFilter = .all`.
- The epic part of the list is `EpicModeFilter.sections(model.epics.rows, ...)`. It replaces the
  "Epic Chats · N open" header, `visibleEpics` (`prefix(8)`), `showAllEpics` and `showAllRow`.
  Every open epic is listed. The `epics.error` line stays at the top of that part.
- Rows: `EpicCardRow` gains `badgeText: String? = nil`. When it is set, the trailing edge shows
  the new `InlineCountBadge` in place of the chevron. That badge is board `.inline-warn-badge`:
  min 20×20, padding 0/6, capsule, `needsYou` fill, `background` text, mono 11 bold, tabular. The
  card stroke becomes `needsYou` at 42 % (board `.cond-epic-row.has-wait`). Conductor rows pass
  `mode: nil` (the section and the dot carry the mode, as on the board) and
  `showsChevron: badgeText == nil`. The second line keeps `EpicChatText.listLine` (kept
  difference K2). The accessibility label adds `waitingText(n)`.
- Conductor Chats and Decision Chats sections show only under All (board `renderConductor`). The
  empty state for "no open chats" is unchanged.
- Counts: `QuickViewModel` (D3) is refreshed with `model.load()` on `.task`, on scene active and
  on pull to refresh. The list never waits on it. Until both Desk reads answer, the counts are
  empty, so no badge shows and the Needs you chip count is hidden (part 1 R1).

### D12 — Fixtures, screenshots and CI (A, the AGENTS.md screenshot rule)

- `FixtureTransport.send`: when the request URL has a `level` query item, it looks up
  `"\(path)?level=\(level)"` first and falls back to `path`. Part 1's task read and the existing
  epic read share `/projects/project-1/items`, and today the task read would receive the epic
  list.
- Routes:
  - The roadmap of `project-1` gains `unplaced` (one open feature, "CND-5241").
  - Epic-1 gets keyed, titled features in place of the id-only ones, keeping 2 running and 8 done.
    One running feature, `CND-4912`, has 3 tasks. One done feature keeps its key. One feature,
    `CND-4911`, is `waiting_on_you` with a direct blocker `CND-4910` and one chain blocker (not
    shown). Its outcome is nil and it is counted, so check any test or screenshot that asserts
    epic-1's counts and update its expected text.
  - A paused epic `epic-3` / `CND-4300` is added, so All shows three sections on both screens.
  - New route `/api/tracker/v1/projects/project-1/items?level=task` holds the tasks, with
    `parent_id`.
  - New route `/api/tracker/v1/items/by-key/<task key>` returns one task item.
  - The existing Desk fixture already gives epic-1 three waiting rows (badge "3").
- `ScreenshotTests.captureScreens`, after `conductor` (which now shows chips and sections), taps
  `epic-filter-needsYou`, checks that CND-4897 is shown and CND-4970 is not, captures
  `conductor-needs-you`, then taps `epic-filter-all`.
- `captureEpicScreens` "Runs → Projects" flow becomes:
  1. Runs → the `Roadmap` segment. Check the switcher shows "CND", the "N running" badge, the
     Autopilot / Standard / Paused headers and the Chat badge "3". Capture `roadmap`.
  2. Tap "Show the 3 tasks of CND-4912" and capture `roadmap-tasks`.
  3. Tap a task row and check the Ticket Quick-View shows the task key. Dismiss it.
  4. Tap Chat on CND-4970 to reach `epic-chat-live`, as before.
  `project-epics` is retired.
- `ci.yml`: in the screen loop, replace `project-epics` with `roadmap roadmap-tasks`, add
  `conductor-needs-you`, and change "of 61" to "of 65". `AGENTS.md`: 61 → 65 (two places).
  README "Runs & Projects tab" becomes "Runs & Roadmap", describing the switcher, chips, cards and
  Quick-View taps. The README has no Conductor tab section today, so none is added there.

## UI

### Approval and ownership

The board exists on the PR base and on its board branch (commit `17f628d`, verified with
`git cat-file`), so the approval gate passes. This change owns board screen 1 (Mobile Roadmap:
nav bar with switcher and running badge, sub-strip segment, chip row, grouped cards, features,
tasks, done footer, Unplaced / Intake, tab bar unchanged) and board screen 3 (Conductor: chip row,
grouped rows with badges, Conductor Chats). Board screen 2 and the sheets belong to part 2
(HARN-5397, merged). Every visible element of screens 1 and 3 maps to a decision above. None is
dropped.

Render recipe: the `ui-evidence` CI job (`UITests/ScreenshotTests.swift` with `-ui-fixtures`,
artifact `ios-simulator-screenshots`). No browser behaviour is involved (no web code), so the
`modern-web-guidance` skill does not apply.

### Visual Delta

Reference PNG: none committed. The board is HTML with explicit CSS, and the numbers above come
from its styles (lines 128-370), read at the PR base.

- (a) Surface elevation:
  - The nav bar and sub-strip stay `sidebar`. The chip row is `background` with a 60 % `border`
    rule, and the scroll body is `background`.
  - Epic cards and Conductor rows are `card`. Inside a card, task rows, blocker chips, the Chat
    button and the paused mode pill are `background`, one step below the card.
  - The corner badge ring is `card` on a card and `sidebar` in a nav bar.
  - The switcher pill is `card` on `sidebar`.
- (b) Shared primitives and compact heights:
  - Reused: `SegmentedSwitcher`, `SectionHeaderLabel` (+ dot), `CornerCountBadge` (+ ring),
    `EpicCardRow` (+ badge), `QuickViewSheet`, `InlineErrorLine`.
  - New: `EpicFilterChipRow`, `InlineCountBadge`, `StatusPill`.
  - Heights: chips 28, Chat button 28, switcher 30, badges 17 and 20, task rows about 26. Every
    tap target is 44.
  - Percent tints are `Color.opacity` over the named surface token, as in part 2 D3. No literal
    colour is used.
- (c) Legacy visuals removed:
  - The project list rows (`ProjectsListView`).
  - The "Epics · tap to open Autopilot Chat" header and the `EpicCardRow` epic list of
    `ProjectDetailView` (the Plane rows are kept, D1).
  - The Conductor "Epic Chats · N open" header, the "Show all N" row and the mode pill on
    Conductor rows.

### Kept differences

- K1: the Runs nav bar keeps its "Runs" title, and the switcher pill shows the key only (the
  board shows key + name and no title). The ticket asks for a compact pill, and the title keeps
  the tab's identity.
- K2: Conductor rows keep the existing second line (`EpicChatText.listLine`: mode, running,
  done, reply age). The board's sample line ("mode · N running · d/t done") has less information,
  and the reply age came from the earlier approved board (`ios-epic-chat.html`).
- K3: Roadmap epic cards have no Brief button, mode control or favourite star (Web has them; the
  board does not).

## Reuse

- `EpicModeFilter`, `EpicAttentionFilter`, `EpicFilterRow` (part 1): reused as is for both
  screens.
- `EpicDecisionCountStore`, `EpicDecisionCounts.badgeText` / `waitingText`: reused as is through
  `QuickViewModel` (D3).
- `QuickViewModel`, `QuickViewSheet`, `TicketQuickViewBody` (part 2): reused. The sheet is
  refactored to take `inboxKey` (D10). The body is refactored to use the shared `StatusPill` (D6).
- `TicketQuickViewCore.statusPill`: refactored into a status/outcome form (D6), A2.
- `ProjectsCore` / `ProjectsModel`: extended with `loadRoadmap` and `selectedProject` (D2, D4),
  A2. `loadEpics` is kept for Plane. `loadEpicOverviews` / `epicOverviews` are left as is: after
  `ProjectDetailView` is deleted they have no App caller, but they stay tested, and removing them
  is outside this ticket.
- `RoadmapTasks.byFeature`, `RoadmapFeature.isRunning`, `RoadmapEpic.done/counted/running`,
  `ConductorAPIClient.projectTasks`: reused as is.
- `ConductorAPIClient.projectRoadmap`: refactored to wrap `projectRoadmapDetail`. Its callers
  (`EpicChatsListCore`, `ProjectsCore.loadEpicOverviews`) are unchanged.
- `AppPreferences` / `AppSession.runsWindow` pattern: copied for `roadmapProjectID` (D2).
- `EpicCardRow`, `SectionHeaderLabel`, `CornerCountBadge`: extended with defaulted parameters, so
  existing callers render unchanged.
- `ProjectDetailView` Plane row look: moved into `RoadmapView` (D1). `ProjectsListView`: removed.
- Sibling views: the chip row is one shared primitive used by both screens (D7). The status pill
  is one shared primitive used by the Roadmap and the Ticket Quick-View (D6).

## Risks

- R1: the Roadmap counts only when both Desk reads answer (part 1 R1). On an older server with no
  foreground read, no badge or Needs you count shows, and the cards still draw.
- R2: a project with thousands of tasks makes several 1000-row reads on each Roadmap load (part 1
  R4). The roadmap read is not held up by them, because the reads run in parallel and the cards
  are stored once both reads return.
- R3: the Conductor list now shows every open epic (no cap). A server with many epics makes a
  longer list. The board asks for this, and the chips narrow it.
- R4: the fixture change to epic-1 features can move counts that other screenshots assert. Task
  6.1 tells the coder to grep and keep or update them.

## Tests

Unit tests only (`swift test --package-path Packages/ConductorCore`); no integration test.
Extended: `ModelDecodingTests`, `ProjectsCoreTests`, `AppPreferencesTests` and
`TicketQuickViewCoreTests`. New: `RoadmapRowsTests`. Filter counts and grouping are covered by
the part 1 `EpicModeFilterTests` (`testChipCountsUseLiveRowsAndDecisionTotals`,
`testAllGroupsByModeWaitingFirstAndDropsEmptySections`, `testFilteredChipsGiveOneUnlabelledSection`,
`testAllKeepsEveryRowWithoutCap`). Swift and Xcode are not on
the eligible build hosts, so `swift test`, the simulator build and `ui-evidence` run in the PR's
`macos-15` CI jobs.
