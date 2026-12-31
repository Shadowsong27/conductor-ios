# Design: ios-epic-decision-counts-core

## Context

Evidence refs: `conductor-ios` `origin/main` @ `f20a924` (same commit as the PR base
`consolidation/HARN-5395-1`); `agentic-conductor` `origin/main` @ `e077ed748` (read only).

- Approved board: `Shadowsong27/conductor-ios` branch `docs/ios-roadmap-and-decision-badge-board`,
  commit `17f628d9d57b355b44f06d8e3596c1104ed1394b`, path
  `docs/design/ios-roadmap-and-decision-badge-preview.html` (ticket: follow_reference). Its script
  defines the rules this part encodes: `fmtBadge(n)` (`n > 99 ? "99+" : String(n)`), the chip
  list in `renderFilterChips` (All = epic count, Needs you = total waiting, one chip per mode),
  `filterEpics`, `renderGroupedSections` (Autopilot → Standard → Paused, empty sections dropped,
  each section sorted by waiting count descending, no cap), and the Quick-View `sheetStack`
  (`openDeskQV`, `openTicketQV(push)`, `popSheet`, `submitDeskAnswer`, `undoDeskAnswer`).
- Web rules (ticket: exact rules): `frontend/src/lib/epic-desk-rows.ts` (`epicDeskRows`,
  `humanDecisionCounts`, HARN-5336); `frontend/src/components/roadmap/roadmap-page.tsx:178-182`
  (badges count only when both Desk reads answered, HARN-5336 D4, D5);
  `frontend/src/lib/ticket-quick-view.ts` (`quickViewReducer`: open, drill, back, close);
  `frontend/src/components/ticket-quick-view/ticket-quick-view-provider.tsx` (deferred answer:
  Send holds it for `UNDO_MS`, Undo clears and reseeds, a second Send posts the earlier one first,
  HARN-5307 D7); `frontend/src/components/desk-page.tsx:96` (`UNDO_MS = 5_000`);
  `frontend/src/lib/desk-decisions.ts` (`parseBrief` for `epic`, line 566; `fetchDeskForeground`,
  `GET /desk/foreground` → `{"foreground": [...]}`, a malformed row fails the read);
  `frontend/src/lib/roadmap-parse.ts` (`RoadmapFeature.blockers`, `tasks_closed`,
  `blocked_tasks`, `RoadmapBlocker`); `frontend/src/lib/roadmap-feature-tasks.ts:65`
  (`tasksByFeature`); `frontend/src/lib/roadmap-lane-build.ts:15` (`taskCounts`);
  `frontend/src/lib/roadmap-api.ts:193` (`fetchProjectTasks`, page size 1000).
- Server: `src/conductor/server/conductor_chat.py:1549` (`GET {PREFIX}/desk/foreground`, decision
  views). `src/conductor/chat/conductor.py` emits `"epic": _desk_brief(epic)` on Desk rows.
- iOS today: `Desk/DeskCore.swift` (Desk list, drafts, immediate answer post),
  `Models/DeskModels.swift` (no `epic`), `Models/RoadmapModels.swift` (`RoadmapFeature` without
  blockers/tasks), `Chat/EpicChatsListCore.swift:264` (private `modeRank`),
  `Refresh/ForegroundPoller.swift` (`PollClock`: `now()` + `sleep(seconds:)`).

## Goals / Non-Goals

Goals: the five done-when items of HARN-5396, in `Packages/ConductorCore` only, with unit tests
that run under `swift test`; copy the board into `docs/design/`.

Non-Goals: any SwiftUI view, sheet, chip or badge rendering; the feature status pill mapping
(Running / Needs you / Done / Planned) and the project switcher (HARN-5398); wiring the store into
the Desk tab badge, Conductor rows and the Epic Chat Inbox (HARN-5397, HARN-5398); replacing
`DeskCore.answer` with a deferred post on the Desk tab itself; a ticket detail read for the ticket
Quick-View body (HARN-5397 decides what the body shows; this part only models the stack).

## Decisions

### D1 — Count rules are a direct port of Web `epic-desk-rows.ts` (A, copies a pattern)

New `Desk/EpicDecisionCounts.swift`, `public enum EpicDecisionCounts` with static functions:

- `rows(decisions:foreground:epicId:) -> [DeskDecision]`: decisions in server order, then foreground;
  a decision id seen twice kept once at its first place; rows of other epics dropped.
- `counts(decisions:foreground:excluding: Set<String> = []) -> [String: Int]`: same rule for every
  epic at once; a row with no `epic` is skipped; ids in `excluding` are skipped (D4).
- `badgeText(_ count: Int) -> String?`: `nil` at 0 or below (hidden, muted healthy zero),
  `"99+"` above 99, else the number. Matches board `fmtBadge` plus its `n > 0` guard.
- `waitingText(_ count: Int) -> String`: "1 decision waiting on you" / "N decisions waiting on you"
  (Web `waitingText`, for accessibility labels in part 2).

Rejected: counting from `RoadmapEpic.decisionCount` (it is the Decisions Log of all statuses,
not open human decisions; Web replaced it with `humanDecisionCounts` in HARN-5336); counting on
the server (needs a second repository, H5, and Web does not).

### D2 — "Open approval gates" are the approval rows of the decisions read; no `/gates` read (A, evidence)

The ticket asks for grouping "across Desk decisions, Your hands items and open approval gates,
matching Desk and Web counts". Web's Roadmap badge reads exactly two feeds
(`roadmap-page.tsx:180`: `humanDecisionCounts(desk, foreground)`); open approval gates on the Desk
arrive in the decisions read as rows with `card_kind: "approval"` (Web `CardKind`,
`desk-decisions.ts:54`; board decision `d3` kind "Approval"), and Your hands items arrive as
`card_kind` `work_order` (decisions read) and `foreground` (foreground read). Counting those two
feeds deduped by decision id covers all three and equals the Web number. Rejected: an extra
`GET /gates` read merged in (Web `isDeskProposal` rows): the Web Roadmap badge does not include
them, so iOS would disagree with Web, which the ticket forbids.

### D3 — `DeskDecision.epic` and the foreground read (A, copies Web parser)

`Models/DeskModels.swift`: add `public struct DeskEpicRef: Decodable, Equatable, Sendable { id,
key?, title }`, decoded leniently like Web `parseBrief` (null when `id` or `title` is missing).
`DeskDecision` gains `public let epic: DeskEpicRef?`, decoded with `lenientDecode`; the memberwise
`init` gains a trailing `epic: DeskEpicRef? = nil` so every existing caller and fixture compiles
unchanged. Add `DeskForegroundList: Decodable` (`foreground: [DeskDecision]`, strict array: a
malformed row fails the read, as Web `fetchDeskForeground` and iOS `DeskDecisionList` do) and
`ConductorAPIClient.deskForeground() async throws -> [DeskDecision]` →
`GET /api/v1/conductor/desk/foreground`, next to `deskDecisions()`.

### D4 — `EpicDecisionCountStore` shape [planner-decided, H3]

New `@MainActor public final class EpicDecisionCountStore` in `Desk/EpicDecisionCounts.swift`,
following the `DeskCore` pattern (`State` struct, `onChange` on change, `loadGeneration` guard):

- `State`: `decisions`, `foreground`, `counts: [String: Int]`, `hidden: Set<String>`,
  `isLoading`, `hasLoaded`, `error: String?`.
- `refresh() async`: bumps the generation, then `async let` on `client.deskDecisions()` and
  `client.deskForeground()` so both run in parallel. Only when both succeed does it store both
  lists and recompute `counts` (Web HARN-5336 D4, D5: badges count only when both reads answered).
  Either failing keeps the last lists and counts and sets `error`; cancellation keeps everything.
  A stale generation drops its answer.
- `count(for epicId:) -> Int`, `badgeText(for:) -> String?`, `rows(for:) -> [DeskDecision]`
  (D1 `rows`, minus hidden ids) and `total: Int` (sum of `counts`) for the Desk tab badge.
- `hide(decisionId:)` / `unhide(decisionId:)`: add or remove from `hidden` and recompute. The
  Quick-View hides a decision while its answer is pending, so every badge drops at once (board
  `submitDeskAnswer` removes it immediately) and Undo restores it. On refresh, a hidden id that is
  absent from both new lists is dropped from `hidden`; a present one stays hidden.
- "Never blocking chat load": the store is a separate object; nothing in `EpicChatCore` or
  `EpicChatsListCore` awaits it. Callers start `refresh()` in their own `Task`.
- "Refresh hook callable after an answer": `refresh()` is public; `QuickViewCore` takes an
  `onAnswered` closure (D7) that part 2 binds to `store.refresh()` and `DeskCore`'s existing
  `onSummaryRefresh` can call the same.

Rejected: folding the counts into `DeskCore` (the Desk tab load would then gate the badge of every
other screen, and `DeskCore` owns drafts the badge does not need); a free function only with no
store (three screens would each re-read both feeds); `actor` instead of `@MainActor` class (every
other core in the package is a `@MainActor` class feeding SwiftUI).

### D5 — Mode and attention filter [planner-decided, H3] following the board

New `Runs/EpicModeFilter.swift`:

- `public enum EpicAttentionFilter: String, CaseIterable, Sendable { case all, needsYou,
  autopilot, standard, paused }` with `label` ("All", "Needs you", "Autopilot", "Standard",
  "Paused", board chip labels) in board order.
- `public protocol EpicFilterRow { var filterEpicId: String { get }; var filterMode: EpicMode
  { get } }`, with conformances for `RoadmapEpic` (`id`, `epicMode`) and `EpicChatRow` (`id`,
  `mode`), so the Roadmap (HARN-5398) and the Conductor tab share one rule.
- `EpicModeFilter.chipCounts(rows:decisionCounts:) -> [EpicAttentionFilter: Int]`: All = row count,
  Needs you = sum of `decisionCounts` over the rows (board `totalWaiting()`, the same number as the
  Desk badge for those epics), each mode = rows in that mode. A view hides a zero count (board
  `c.cnt > 0`).
- `EpicModeFilter.filter(_:by:decisionCounts:)`: Needs you keeps rows with count > 0; a mode keeps
  that mode; All keeps every row.
- `EpicModeFilter.sections(_:filter:decisionCounts:) -> [EpicModeSection<Row>]`
  (`mode: EpicMode?`, `rows`): for All, one section per mode in Autopilot → Standard → Paused,
  empty sections dropped; any other filter gives one section with `mode == nil`. Inside every
  section rows sort by decision count descending, ties keep input order (stable), so waiting
  epics come first. No cap on rows (the old 8-item cap is not carried over).
- `EpicMode.sectionRank` (`autopilot` 0, `standard` 1, `paused` 2) replaces the private
  `EpicChatsListCore.modeRank`; same values, so the existing list order is unchanged.

Rejected: "Needs you" chip = number of waiting epics (the board's chip shows `totalWaiting()`, the
decision total; the board binds); filter state inside a core class (it is a pure function of rows
and counts; the view keeps the chosen chip).

### D6 — Roadmap feature + task models (A, copies Web `roadmap-parse.ts` and lane rules)

`Models/RoadmapModels.swift`:

- `RoadmapBlocker: Decodable` (`id`, `key?`, `title`, `level?`, `status`, `openGate`
  (`open_gate`), `held`, `waitingTaskId?`, `waitingTaskKey?`), lenient fields like the file's
  existing types.
- `RoadmapFeature` gains `blockers: [RoadmapBlocker]` (failable array, a bad blocker is skipped),
  `tasksClosed: Bool` (`tasks_closed`, missing reads false), `blockedTasks: Int`
  (`blocked_tasks`, missing or non-integer reads 0). The memberwise init gains defaulted
  parameters so callers compile unchanged.
- `RoadmapTask: Decodable, Identifiable` (`id`, `key?`, `title`, `status`, `outcome?`,
  `parentId?` (`parent_id`), `rank: Double`) with `isCounted` (outcome nil, done or failed, the
  rule `RoadmapFeature.isCounted` already uses) and `isDone` (outcome `done` or status
  `awaiting_consolidation`, Web `taskCounts`).
- `RoadmapTaskPage: Decodable` (`items` lossy, `total`).
- `public struct RoadmapTaskCount: Equatable, Sendable { done, total }` and
  `public enum RoadmapTasks { static func byFeature(_:) -> [String: [RoadmapTask]];
  static func counts(_:) -> [String: RoadmapTaskCount] }`: counted tasks with a parent only,
  each list sorted by rank then id (Web `tasksByFeature`, `taskCounts`).
- `ConductorAPIClient.projectTasks(projectID:) async throws -> [RoadmapTask]`:
  `GET /api/tracker/v1/projects/{id}/items?level=task&include_goal=false&limit=1000&offset=N`,
  paged until `total` is reached or a page comes back empty (guards a server that under-reports;
  Web loops on `total` alone). Placed in `ConductorAPIClient+EpicChat.swift` under
  `// MARK: - Roadmap`, next to `projectRoadmap`.

Rejected: extending `TrackerItem` with `parent_id`/`outcome` (it backs project and epic lists
across `ProjectsCore` and `RunsCore`; a separate task type keeps that model untouched); reading
tasks per feature (`N` requests per roadmap; Web reads the project's tasks once).

### D7 — `QuickViewCore` state model [planner-decided, H3]

New `Desk/QuickViewCore.swift`, `@MainActor public final class QuickViewCore`:

- `public enum QuickViewEntry: Equatable, Sendable { case inbox(epicId: String);
  case desk(decisionId: String); case ticket(QuickViewTicket) }` with `QuickViewTicket` (`level:
  .epic/.feature/.task`, `id`, `key?`, `title`). Board `sheetStack` entry kinds.
- Stack (Web `quickViewReducer`): `open(_:)` replaces the stack with one entry; `drill(_:)` pushes
  unless the top is the same entry; `back()` pops when the stack has more than one entry and is a
  no-op otherwise; `close()` empties the stack. `canGoBack` = count > 1 (board `hasBack`).
- Desk draft: entering a `.desk` entry seeds a `DeskCore.AnswerDraft` from the decision the
  store holds (`DeskCore.initialPick`), `setPicked` / `setWords` follow `DeskCore` rules, and the
  answer body comes from the shared `DeskCore.answerBody(decision:draft:)` (D8).
- `send() `: posts nothing yet. Any earlier pending answer is posted first (Web D7). The new
  `PendingAnswer` (`decisionId`, `text`, `optionId`, `draft`, `expiresAt = clock.now() + 5 s`)
  is stored, `store.hide(decisionId:)` runs, and a timer `Task` sleeps on the injected
  `PollClock` (reused from `Refresh/ForegroundPoller.swift`) then calls `flush()`.
- `undo()`: when a pending answer exists, cancels the timer, clears it, calls
  `store.unhide(decisionId:)`, and restores the held draft on the desk entry (Web "Undo clears it
  and reseeds"). After the post starts, Undo is a no-op.
- `flush()`: posts `client.answerDecision`. Success, or `unknown_decision` 404 /
  `group_answered` 409 (`DeskCore.isAlreadyAnswered`), bumps `answeredVersion` and calls
  `onAnswered` (the refresh hook, D4). Any other failure unhides the decision, restores the draft
  and sets `state.error` from `conductorErrorMessage`.
- `close()` keeps a pending answer: it still posts when the window ends (Web: a held answer is
  never lost on close).
- Constants: `public static let undoWindow: TimeInterval = 5` (Web `UNDO_MS`).

Rejected: posting at once and "undoing" with a second request (no server undo endpoint exists);
a separate stack type per sheet (one stack drives Inbox → Desk → ticket → Back on the board);
`Date()` and `Task.sleep` directly (untestable; `PollClock` already exists for this).

### D8 — Share the Desk draft rules (A2, minor reuse inside one repository, per agent-practices DR3)

`DeskCore.initialPick(for:)` and `isAlreadyAnswered(_:)` become `static` with internal (module)
access, and a new `public static func answerBody(decision: DeskDecision, draft: AnswerDraft) ->
AnswerBody?` holds the body rule that `answerBody(for:)` now calls. Behaviour of `DeskCore` is
unchanged (covered by the existing `DeskCoreTests`).

### D9 — Board copy and hygiene (A, AGENTS.md rule)

Copy the board byte for byte to `docs/design/ios-roadmap-and-decision-badge-preview.html`, except
board line 849: the sample goal `"Enforce maxWorkers=2 on <internal-host>."` names a host the
`repo-guards` hygiene check rejects (`.github/workflows/repo-guards.yml` extra pattern); it becomes
`"Enforce maxWorkers=2 on execution hosts."` (AGENTS.md: board copies have sample hostnames
neutralized). Add the file to the approved-board list in `AGENTS.md`.

## UI

No user-visible page or component changes in this part: no `App/` file, no screenshot change.
The board is copied for parts 2 and 3; its render-and-compare task belongs to those parts. No
browser behaviour is involved (no web code).

## Reuse

- `DeskCore` (`Desk/DeskCore.swift`): refactored (D8): draft seeding, body and already-answered
  rules become shared statics used by `QuickViewCore`; no behaviour change.
- `DeskDecision` / `DeskDecisionList` (`Models/DeskModels.swift`): extended with `epic` (D3);
  `DeskForegroundList` reuses `DeskDecision` for foreground rows (same decision view on the wire).
- `ConductorAPIClient` `get`, `percentEncodedSegment`, `LossyArray`, `lenientDecode`,
  `FailableDecodable` (`Networking/`, `Models/LenientDecoding.swift`): reused for the new reads.
- `PollClock` / `SystemPollClock` (`Refresh/ForegroundPoller.swift`): reused as the Quick-View
  timer clock (D7).
- `EpicChatsListCore.modeRank`: refactored into `EpicMode.sectionRank` and reused by D5 (A2).
- `RoadmapFeature` / `RoadmapEpic` (`Models/RoadmapModels.swift`): extended (D6);
  `RoadmapEpic.decisionCount` left as is (it is the Decisions Log count other screens read).
- `TrackerItem` / `TrackerItemList`: left as is (D6 rejected option).
- `EpicChatRow`: extended only by the `EpicFilterRow` conformance.
- `conductorErrorMessage(for:)`: reused for store and Quick-View errors.

## Risks

- R1: Web counts only when both reads answered; if the foreground read keeps failing on an older
  server, the badge never shows. Accepted for parity; `state.error` lets part 2 decide a fallback.
- R2: `DeskDecision.epic` absent on an older server: every row then has no epic, counts are empty
  and badges hide (muted zero), never wrong.
- R3: A pending answer during an app kill is lost (Web posts on unload; iOS has no equivalent
  hook in Core). Part 2 can call `flush()` on scene background; noted in the hand-off.
- R4: `projectTasks` on a project with thousands of tasks makes several 1000-row reads; same as
  Web.

## Tests

Unit tests only (`swift test --package-path Packages/ConductorCore`); no integration test. New
files `EpicDecisionCountsTests.swift`, `EpicModeFilterTests.swift`, `QuickViewCoreTests.swift`;
extended `ModelDecodingTests.swift` (roadmap and Desk decode) and `ConductorAPIClientTests.swift`
(paged task read). TCs are in `tasks.md`. Swift is not installed on the eligible build hosts
(checked on this host: `which swift` is empty), so `swift test` and the simulator build are proven
by the `ci.yml` `macos-15` job on the pull request.
