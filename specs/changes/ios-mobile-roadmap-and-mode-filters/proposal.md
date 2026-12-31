# Proposal: ios-mobile-roadmap-and-mode-filters

Ticket HARN-5398 (part 3 of 3 of HARN-5394). Repository `Shadowsong27/conductor-ios`, `App/Runs`,
`App/Conductor` and the small `ConductorCore` additions those screens need. One pull request
against `consolidation/HARN-5395-1`.

## Why

The approved board `docs/design/ios-roadmap-and-decision-badge-preview.html` (branch
`docs/ios-roadmap-and-decision-badge-board`, commit `17f628d9d57b355b44f06d8e3596c1104ed1394b`;
the copy is on `consolidation/HARN-5395-1` @ `1859de9`) draws a Mobile Roadmap (screen 1) and a
Conductor tab with mode filter chips and grouped sections (screen 3). Parts 1 and 2 (HARN-5396,
HARN-5397) built the data layer (`EpicDecisionCountStore`, `EpicModeFilter`, roadmap feature
blockers and tasks, `projectTasks`) and the Ticket Quick-View sheet. No screen uses them yet for
the Roadmap or the Conductor tab:

- Runs → **Projects** (`App/Runs/ProjectsListView.swift`, `ProjectDetailView.swift` @ `1859de9`)
  is a plain list of projects. A tap opens a list of epic rows. There are no features, tasks,
  blockers, decision badges, filters or project memory.
- `ConductorChatsView` (`App/Conductor/ConductorChatsView.swift:99-104`) caps the epic list at 8
  rows (`prefix(8)`) and orders it by mode then running count. A waiting epic can sit below the
  cap. It shows no decision count and has no filter.
- The roadmap read keeps only `epics` (`RoadmapResponse`,
  `ConductorAPIClient+EpicChat.swift:303`). It drops `unplaced`, which the board's
  "Unplaced / Intake" section needs. `RoadmapBlocker` has no `via_blocker_id`, so the phone
  cannot keep only direct blockers the way Web `roadmap-mobile-list.tsx` does.

## What Changes

- Rename the Runs tab's second segment **Projects** → **Roadmap** (board sub-strip). Replace
  `ProjectsListView` and `ProjectDetailView` with a Mobile Roadmap for one project at a time.
- Remember the last viewed project in `AppPreferences` (`roadmap.projectId`). Show a compact
  project switcher pill (project key + ▾, a `Menu` of projects) and an "N running" badge in the
  nav bar while the Roadmap segment is shown.
- Show filter chips All, Needs you, Autopilot, Standard and Paused with live counts. All groups
  the epics Autopilot → Standard → Paused, with waiting epics first (part 1 `EpicModeFilter`).
- Epic cards show key, title, done/total, a mode pill, the running count and a Chat button with an
  amber corner badge. Below them come the open features with a status pill, "after KEY" blocker
  chips and an "N tasks" toggle that expands the tasks. A collapsible "✓ N done" footer follows.
  The open Unplaced / Intake features come last.
- A tap on an epic key or title, a feature, a task, a done feature or an unplaced feature opens
  the Ticket Quick-View from part 2, in the same sheet stack.
- `ConductorChatsView`: the same chip row and mode-grouped sections, waiting epics first, an
  amber count badge on waiting rows, and no 8-row cap.
- Core: decode `unplaced` (`ProjectRoadmap`, `projectRoadmapDetail`) and
  `RoadmapBlocker.viaBlockerId`. Add `ProjectsCore.loadRoadmap` (roadmap and tasks read in
  parallel) and the project selection rule. Add the pure `RoadmapRows` rules (open and finished
  features, blocker chips, running count, labels). Extract `TicketQuickViewCore.statusPill` into a
  status/outcome form that feature and task rows reuse.
- Shared App primitives: `EpicFilterChipRow`, a dot on `SectionHeaderLabel`, `InlineCountBadge`,
  `StatusPill`, and a ring colour on `CornerCountBadge`.
- Fixtures and screenshots: `roadmap`, `roadmap-tasks` and `conductor-needs-you` (Light and
  Dark), plus the updated `conductor`. `project-epics` is retired. The PNG count goes from 61 to
  65 in `ci.yml` and `AGENTS.md`. The README Runs section is updated.

## Impact

- Code: 29 files, tests included (see `tasks.md`). Under 40, one part.
- Behaviour: Runs → Roadmap replaces Runs → Projects. The Conductor tab lists every open epic,
  grouped, with no cap. Under a non-All chip the Conductor and Decision chat sections are hidden
  (board `renderConductor`). The Ticket Quick-View status pill uses the board's tinted
  `status-pill` look (part 2 drew one neutral capsule for every tone).
- Server: no change. Every read exists (`/projects/{id}/roadmap` with `unplaced`,
  `/projects/{id}/items?level=task`, the Desk reads, the tracker item reads).
- Seeds and definitions: none. Ops: none. No migration.
- Left out: editing the epic mode from the Roadmap (Web `EpicModeControl`), favourites, the
  Brief button on a card, the Hide Proposed / Hide Later toggles, intake child cards inside a
  feature's task list, and an app-wide shared decision store (design D3).
