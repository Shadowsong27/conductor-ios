# Proposal: ios-epic-decision-counts-core

Ticket HARN-5396 (part 1 of 3 of HARN-5394). Repository `Shadowsong27/conductor-ios`,
`Packages/ConductorCore` only. One pull request against `consolidation/HARN-5395-1`.

## Why

The approved board `docs/design/ios-roadmap-and-decision-badge-preview.html` (branch
`docs/ios-roadmap-and-decision-badge-board`, commit `17f628d9d57b355b44f06d8e3596c1104ed1394b`)
adds four things to the iOS app: a per-epic human-decision badge (Roadmap card, Conductor row,
Epic Chat Inbox corner), mode and attention filter chips with grouped sections, a Mobile Roadmap
whose features expand into their tasks, and a Desk/ticket Quick-View sheet with Answer, Undo and
Back. Parts 2 and 3 (HARN-5397, HARN-5398) build the screens. They need a tested data layer
first, and today `ConductorCore` has none of it:

- No per-epic human count exists. `RoadmapEpic.decisionCount` is `decision_count`, the epic's
  Decisions Log rows of all statuses (Web `roadmap-parse.ts`: "HARN-4842 D11: the epic's
  Decisions Log rows, all statuses"), not the open decisions waiting on the operator. Web counts
  the badge from the Desk decisions read plus the Desk foreground read
  (`frontend/src/lib/epic-desk-rows.ts`, `humanDecisionCounts`, HARN-5336).
- `DeskDecision` (`Models/DeskModels.swift` @ `f20a924`) does not decode the row's `epic`, and the
  client has no `GET /api/v1/conductor/desk/foreground` read (Your hands items).
- `EpicChatsListCore` sorts by mode then running count with a private `modeRank`
  (`Chat/EpicChatsListCore.swift:264`); no filter, no live counts, no waiting-first order.
- `RoadmapFeature` (`Models/RoadmapModels.swift`) has no blockers, no `tasks_closed` /
  `blocked_tasks`, and no task model or task read exists.
- No Quick-View state exists: `DeskCore.answer` posts at once (no Undo), and there is no
  navigation stack.

## What Changes

- Decode `epic` (id, key, title) on `DeskDecision`; add `DeskForegroundList` and
  `ConductorAPIClient.deskForeground()`.
- Add `EpicDecisionCounts` (pure rules ported from Web `epic-desk-rows.ts`: rows of one epic,
  counts per epic deduped by decision id, badge text hidden at 0 and capped at `99+`) and the
  `@MainActor` `EpicDecisionCountStore` that reads decisions and foreground in parallel, counts
  only when both reads answer, hides a decision while an answer is pending and exposes
  `refresh()` for callers after an answer.
- Add `EpicAttentionFilter` (All, Needs you, Autopilot, Standard, Paused) with live chip counts,
  filtering, and All grouping Autopilot → Standard → Paused with waiting epics first and no cap.
  `EpicChatsListCore` reads the shared section order.
- Extend `RoadmapFeature` with blockers, `tasksClosed`, `blockedTasks`; add `RoadmapBlocker`,
  `RoadmapTask`, `RoadmapTaskCount`, task grouping/count rules (Web `tasksByFeature`,
  `taskCounts`) and `ConductorAPIClient.projectTasks(projectID:)` (paged task read).
- Add `QuickViewCore`: navigation stack (open, drill, back, close) over inbox, Desk decision and
  ticket entries; Desk answer held for a 5-second Undo window (Web HARN-5307 D7) then posted;
  Undo restores the draft and the badge; a refresh hook runs after the post.
- Make `DeskCore.initialPick` / `answerBody` / `isAlreadyAnswered` shareable statics so the
  Quick-View reuses the Desk draft rules.
- Copy the approved board into `docs/design/` (one hostname neutralized for the hygiene guard)
  and list it in `AGENTS.md`.
- Unit tests in `ConductorCoreTests` for counts (0, 1, many, 99+), store refresh, filter and
  grouping, roadmap feature+task decoding, task paging, and Quick-View answer/undo/stack.

## Impact

- Code: `Packages/ConductorCore` only (3 new source files, 6 edited source files, 3 new and
  2 edited test files). No `App/` change, no screen, no screenshot change (still 55 PNGs).
- Docs: `docs/design/ios-roadmap-and-decision-badge-preview.html` (new), `AGENTS.md` (board list).
- Behaviour: none visible until HARN-5397 / HARN-5398 wire the store and cores into views.
  `EpicChatsListCore` ordering is unchanged (same rank values).
- Server: no change; every endpoint read already exists on `agentic-conductor` `origin/main`.
- Left out: every view, the feature status chip/pill mapping, project switcher, wiring the badge
  into the Desk tab and Conductor rows (HARN-5397, HARN-5398); a separate `/gates` read (D2).
