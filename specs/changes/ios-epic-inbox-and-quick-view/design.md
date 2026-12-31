# Design: ios-epic-inbox-and-quick-view

## Context

Evidence refs: `conductor-ios` `origin/consolidation/HARN-5395-1` @ `d4d78b5` (the PR base; it
holds part 1, HARN-5396), `origin/main` @ `f20a924`; `agentic-conductor` `origin/main` @
`e077ed748` (read only). Line numbers below are at those commits.

- Ticket done-when (HARN-5397): Inbox icon button beside Brief & Log with an amber numeric corner
  badge (hidden at 0, `99+`) from the core store; Inbox sheet (key, kind pill Decision / Your hands
  / Approval, relative age, 2-line title, Open all on Desk); Desk Decision Quick-View from a row or
  an Action Card "Review Desk item" button (kind pill, key, clickable parent epic breadcrumb, title,
  context bullets, Why #1, numbered selectable option cards with uniform 1px borders, optional note,
  Send answer, Undo banner, Desk deep-link); ticket chips and parent breadcrumbs open the Ticket
  Quick-View in the same stack (level badge, key, title, status pill, blockers, goal, parent
  breadcrumb, linked open Desk decision card drilling into the Desk Quick-View with Back); answering
  refreshes counts at once; 5-tab bar, theme tokens and 1px borders untouched; Light and Dark
  screenshots of the toolbar badge, Inbox sheet and both Quick-View sheets.
- Approved board: `docs/design/ios-roadmap-and-decision-badge-preview.html` (copied in part 1 from
  branch `docs/ios-roadmap-and-decision-badge-board`, commit
  `17f628d9d57b355b44f06d8e3596c1104ed1394b`, present at `d4d78b5`). Screen 2 "Epic Chat +
  Quick-View": nav bar lines 682-700, `renderChat` 1161-1201, sheet stack 1205-1266,
  `renderSheet` 1304-1428, styles 399-417 and 460-631. Epic policy `ui_design_board: required`: the
  board exists and binds.
- Part 1 core (at `d4d78b5`): `Desk/EpicDecisionCounts.swift` (`EpicDecisionCounts.rows/counts/
  badgeText/waitingText`, `EpicDecisionCountStore` with `refresh`, `rows(for:)`, `badgeText(for:)`,
  `hide`/`unhide`, `state.decisions/foreground`), `Desk/QuickViewCore.swift` (`QuickViewEntry`
  `.inbox/.desk/.ticket`, `QuickViewTicket`, `open/drill/back/close`, `setPicked/setWords`, `send`,
  `undo`, `flush`, `state.pending`, `state.drafts`, `onAnswered`).
- Web parity: `frontend/src/components/autopilot/epic-desk-popover.tsx` (Inbox list, `focusKeyOf`,
  `kindLabelOf`, `ageOf`, "Open all on Desk"); `autopilot-chat-toolbar.tsx:118` (no Inbox when the
  list is empty); `frontend/src/lib/epic-desk-rows.ts:39-48` (`isHandsRow`: `card_kind`
  `work_order` or `foreground`; `kindLabelOf`); `autopilot-action-card.tsx:130-145` (Desk
  Quick-View from a hand-off card using `desk_decision_id`); `frontend/src/lib/ticket-quick-view.ts`
  (stack; a Desk entry id is "the decision UUID or, until the read resolves it, the member ticket
  key"; `quickViewStatus`); `frontend/src/lib/desk-quick-view.ts:219-262` (`readTicketContext`:
  blockers from links, at most 5 read, only open ones kept; linked decision = open decision with the
  item as a member).
- Server reads (all exist): `GET /api/tracker/v1/items/{item_id}` → `ItemDetail` (ItemOut fields +
  `links`), `GET /api/tracker/v1/items/by-key/{key}` → `ItemByKey`
  (`src/conductor_tracker/api.py:1599`, `:1626`; `contracts.py:1317` `LinkOut`, `:1344`
  `ItemDetail`); `desk_decision_id` on hand-off actions (`autopilot_actions.py:149`).
- iOS today: `App/Epic/EpicChatView.swift` (toolbar 82-89, `EpicSheet` enum 5-23, one
  `.sheet(item:)` 105, `briefButton` 140-166, `sessionsButton` 168-180, `storedRow` 510-531);
  `App/Epic/EpicActionCard.swift` (hand-off card, no button); `App/Chat/MessageText.swift`
  (inline markdown `AttributedString`, `openURL` handler allows only http/https);
  `App/Chips.swift` (`SourceBadge`, `SourceBadge.epicMode`, `CompactButton`);
  `App/RootTabView.swift` (private `selection`, Desk badge from `MobileSummary`);
  `App/Desk/DeskListView.swift` (inline `NavigationLink` to `DecisionDetailView`);
  `App/ThemeStore.swift:152-158` (tab badge: `warning` fill, `background` text);
  `App/UIFixtures.swift` (route table, unknown path → 404); `UITests/ScreenshotTests.swift`
  (`captureEpicScreens` 310-518); `.github/workflows/ci.yml:255-268` (screen list, "of 55").

## Goals / Non-Goals

Goals: every HARN-5397 done-when item, on Epic Chat; the core additions those screens need, with
unit tests; Light (notion-light) and Dark (catppuccin-frappe) screenshots of the badge, the Inbox
sheet and both Quick-Views.

Non-Goals: Mobile Roadmap, project switcher, mode filter chips, Conductor tab grouping and row badges
(HARN-5398); a Quick-View opened from the Desk, Conductor or Runs tabs; changing the Desk tab list,
its answer flow or its tab badge source; a ticket's runs, events or full page; editing a ticket.

## Decisions

### D1 — Inbox button hidden at 0, badge from the store (A, per board line 1166 and Web toolbar:118)

`inboxButton` goes first in the trailing `ToolbarItemGroup`: Inbox, Brief & Log, Sessions (board
lines 685-697). Icon `tray` (SF Symbol for lucide `Inbox`, the same metaphor as the Desk tab's
`tray.full`), 15 pt, `Theme.mutedForeground`, 32×44 tap area like `sessionsButton`. The corner badge
is `CornerCountBadge(text:)` (new in `App/Chips.swift`): capsule, min width 17, height 17, padding
4, `Theme.needsYou` fill, `Theme.background` text (the tab-badge pair, `ThemeStore.swift:152-158`),
10 pt bold monospaced digits, offset (6, −6) at top-right, a 2 pt ring of `Theme.sidebar` (board
`.corner-badge.on-sidebar`: the nav bar is `sidebar`, `ThemeStore.swift:147`). Text is
`store.badgeText(for: route.id)`. The button is drawn only when that text is non-nil: the board
hides the whole anchor at 0 (`classList.toggle("hidden", n === 0)`) and Web draws no Inbox for an
empty list. The badge is therefore never shown with 0, which meets "hidden at 0".
Accessibility label: `"\(EpicDecisionCounts.waitingText(n)) for \(route.displayKey)"`.

Rejected: always showing the button with an empty sheet (differs from both the board and Web).

### D2 — One `QuickViewModel` per Epic Chat screen [planner-decided, H3]

New `App/Desk/QuickViewModel.swift`, `@MainActor final class QuickViewModel: ObservableObject`. It
owns one `EpicDecisionCountStore`, one `QuickViewCore` (bound to that store, `onAnswered` →
`store.refresh()` then `afterAnswer?()`) and one `TicketQuickViewCore` (D5). It publishes their
states (`counts: EpicDecisionCountStore.State`, `quickView: QuickViewCore.State`,
`ticket: TicketQuickViewCore.State`) through their `onChange` hooks, the same way as `DeskModel`.
`EpicChatView` holds it as a `@StateObject`, built from the same credentials and transport as
`EpicChatModel`. `var afterAnswer: (() -> Void)?` is set by the view in `.task` to
`session.refreshSummary()` (the view reads `@EnvironmentObject AppSession`, already in the
environment from `ConductorMobileApp`), so the Desk tab badge refreshes after a post.

Refresh points: `.task` on appear; scene back to `.active` (next to the existing
`handleScenePhase`); opening the Inbox sheet; after an answer (`onAnswered`). The chat never waits
on it (part 1 D4). On scene `.background`, `await quickView.flush()` posts a held answer (part 1 R3).

Rejected: one app-wide store on `AppSession` (Conductor rows and Roadmap badges are HARN-5398;
an app-wide store also needs a credentials-change rebuild that no Epic Chat screen needs; HARN-5398
can lift this model when it needs sharing); polling (Web polls the Desk interval, but iOS refreshes
on foreground and on sheet open, which is the existing iOS pattern of `EpicChatModel.wake()`).

### D3 — Sheet presentation and stack rendering [planner-decided, H3]

`EpicSheet` gains `case quickView` (id `"quick-view"`). `quickViewModel.open(_:)` / `drill(_:)`
call the core and set `sheet = .quickView` if it is not already set. Dismissing the sheet (swipe or
✕) calls `quickView.close()` in `handleSheetDismiss`. A held answer still posts (part 1 D7).
New `App/Desk/QuickViewSheet.swift` draws the top entry of `quickView.state.stack`. When the stack
empties it calls `dismiss`.

- Container: `.presentationDetents([.fraction(0.86), .large])` (board `.sheet { max-height: 86% }`),
  `.presentationDragIndicator(.visible)`, `.presentationBackground(Theme.popover)`, corner radius 16.
- Header (`QuickViewHeader`, board `.qv-head`): `Theme.card` fill, 1 px `Theme.border` bottom rule,
  padding 10/12. Left: "‹ Back" `CompactButton` when `canGoBack`; level pill; key (12.5 pt mono bold
  `Theme.foreground`). Right: optional trailing button ("Desk ↗"); ✕ (`xmark`, `Theme.mutedForeground`).
  All controls 26 pt high in a 44 pt tap frame.
- Body: `ScrollView`, `Theme.background`, padding 12/14/16, spacing 10 (board `.qv-scroll`).
- Level pill (`QuickViewLevelPill` in `Chips.swift`): 10.5 pt semibold uppercase, capsule, 1 px
  border. Neutral: `background` fill, `border`, `mutedForeground`. Desk tone: `needsYou` at 14 %
  over `card`, border `needsYou` at 38 %, text `needsYou` (board `.qv-level.desk`).
- Kind pill (`DeskKindPill`): 10 pt mono semibold capsule. Decision and Approval use `needsYou` at
  15 % with `needsYou` text; Your hands uses `primary` at 15 % with `primary` text (board
  `.kind-pill`, `.kind-pill.hands`).
- Percent tints are `Color.opacity` over the named surface token, the way `Theme.pillActiveBackground`
  mixes. No literal colour.

Rejected: a `NavigationStack` inside the sheet (the board has its own "‹ Back" header and one sheet
surface; the core stack already holds the state); a second `.sheet` modifier (the view keeps one
`sheet(item:)`, which avoids SwiftUI's double-sheet conflicts).

### D4 — Inbox sheet body (A, copies board `renderSheet` inbox branch and Web popover)

New `App/Desk/EpicInboxBody.swift`. Header: Desk level pill, `route.displayKey`, "· N waiting"
(12 pt muted), ✕. Rows are `store.rows(for: epicId)` in store order (part 1 D1), each a `dec-card`
button: `Theme.card`, 1 px `Theme.border`, radius `Theme.panelCornerRadius`, padding 10/11. Meta line:
`EpicDecisionCounts.focusKey(row)` (11 pt mono `primary`), kind pill
(`EpicDecisionCounts.kindLabel(row)`), age at the trailing edge (`AgeFormatter.text(from:
oldestFiledAt, now:)` in 11 pt mono muted, omitted when `oldestFiledAt` is nil). Title
`row.title`, 13.5 pt, `.lineLimit(2)`. A tap drills `.desk(decisionId: row.id)` (board
`openDeskQV(..., false)` pushes, so Back returns to the Inbox). Empty: an `empty-card` "All caught up
for KEY." The footer button "Open all on Desk ↗" (`sheet-footer-btn`: full width, 36 pt, `card`,
1 px border, `primary` text) runs D8.

### D5 — `TicketQuickViewCore` and the tracker item read [planner-decided, H3]

Core, new `Models/TicketModels.swift`:

- `public struct TicketItem: Decodable, Equatable, Sendable`: `id`, `level: String?`, `key: String?`,
  `title`, `status: TrackerItemStatus`, `outcome: String?`, `goal: String?`, `parentId: String?`
  (`parent_id`), `epicMode: EpicMode?` (`epic_mode`), `links: [TicketLink]` (lossy, missing reads
  `[]`). Lenient like `TrackerItem`. `id` is required; a missing `title` reads "".
- `public struct TicketLink: Decodable, Equatable, Sendable`: `fromItemId` (`from_item_id`),
  `toItemId` (`to_item_id`), `kind`.

`ConductorAPIClient+EpicChat.swift`, new `// MARK: - Tracker items`:
`trackerItem(id:)` → `GET /api/tracker/v1/items/{id}`; `trackerItem(key:)` →
`GET /api/tracker/v1/items/by-key/{key}`, each segment through `percentEncodedSegment`.

New `Desk/TicketQuickViewCore.swift`, `@MainActor public final class TicketQuickViewCore`
(`DeskCore` pattern: `State`, `onChange`, generation guard):

- `State`: `ticket: QuickViewTicket?`, `item: TicketItem?`, `parent: TicketItem?`,
  `blockers: [TicketItem]`, `isLoading`, `error: String?`.
- `load(_ ticket: QuickViewTicket) async`: reads by key when `ticket.key` is non-empty, else by id.
  A failure sets `error` (`conductorErrorMessage`) and keeps `ticket` so the header still shows
  key and title. After the item read, the parent read (when `parentId` is set) and the blocker
  reads run in parallel. Each read fails on its own and only drops its own part (Web D10).
- `static func blockerIds(of item: TicketItem) -> [String]`: a `blocks` link into the item gives
  its `fromItemId`, and a `waits_on` link out of it gives its `toItemId`. The list is deduped in
  link order (Web `afterAndBlocks`). At most `blockerReadLimit = 5` are read, and only those with
  `outcome == nil` are kept (Web `BLOCKER_READ_LIMIT`, "open blockers"). Web reads blockers only
  for `blocked` items. iOS reads them whenever links name one, because the board shows feature
  blockers on a waiting feature (board line 775, f4).
- `static func linkedDecision(for item: TicketItem, store state: EpicDecisionCountStore.State)
  -> DeskDecision?`: the rows are `state.decisions + state.foreground`, without `state.hidden`. For
  an epic (`level == "epic"`), the first row whose `epic?.id == item.id` (board `openEpicQV`:
  `linkedDecisionId: ep.decisions[0]`). Otherwise, the first row with a member whose `itemKey ==
  item.key` (Web `memberOf`; iOS `DeskMember` has `itemKey`, not an id). nil when none.
- `static func statusPill(for item: TicketItem) -> TicketStatusPill` (`label`, `tone`:
  `.neutral/.primary/.warning/.success/.destructive`). The labels follow board `statusPillHtml`
  (Running / Needs you / Done / Planned) and add the Web closed states. Order: `outcome == "done"`
  or status done → Done/success. Outcome failed or status failed → Failed/destructive. Any other
  outcome, or cancelled/split/closed → Closed/neutral. running/in_progress → Running/primary.
  waiting_on_you/your_hands → Needs you/warning. blocked → Blocked/warning. Anything else →
  Planned/neutral. An epic shows its mode with `SourceBadge.epicMode` in the view instead (Web
  `quickViewStatus` shows the epic's drive state, not its status).

A chip only knows a key. The view opens `.ticket(QuickViewTicket(level: .task, id: key, key: key))`,
and the body shows the level from `item.level` once read. Web uses the same rule for a Desk entry
id, which is the ticket key until the read resolves it (`ticket-quick-view.ts` `DeskTarget`).
`QuickViewTicket` is unchanged.

Rejected: reading tickets in the App layer (no unit tests there); extending `TrackerItem` (it backs
project and epic lists; part 1 D6 kept it untouched for the same reason); reading links with a
separate `/links` call (`ItemDetail` already carries `links`); Desk-list read for the linked
decision (the store already holds both lists).

### D6 — Ticket Quick-View body (A, copies board `renderSheet` ticket branch)

New `App/Desk/TicketQuickViewBody.swift`. Header: Back, level pill (`item.level` or the entry
level, uppercased), key. While loading it shows a `ProgressView`; on error, an `InlineErrorLine`.

- Parent breadcrumb (`qv-crumb`, shared view `QuickViewCrumb`): `card` fill, 1 px border, radius 5,
  key in 11.5 pt mono `primary`, then "Parent ›" in muted. It is shown when `parent` loaded. A tap
  drills `.ticket(QuickViewTicket(level: parent level, id: parent.id, key: parent.key, title:
  parent.title))`. The board crumb names the parent key but always opens the epic. iOS opens the
  real parent, which is the item the crumb names.
- Title 16 pt semibold. Then a wrapping row: status pill (D5 tone → `SourceBadge` style
  `.primary/.warning/.success/.neutral`; destructive uses `Theme.destructive` text on the neutral
  pill), and for each open blocker a `blocker-chip` "after KEY" (board sample `"after HARN-5174"`).
- Goal card (`surface-card`): "GOAL" label (10.5 pt semibold uppercase muted), then `item.goal` at
  13 pt. It is omitted when the goal is empty.
- Linked decision card (`dec-card` with border `needsYou` at 45 %): kind pill, focus key, "Tap to
  answer ›", 2-line title. A tap drills `.desk(decisionId:)`.

### D7 — Desk Decision Quick-View body (A, copies board `renderSheet` desk branch)

New `App/Desk/DeskQuickViewBody.swift`. The decision is found in `counts.decisions +
counts.foreground` by id. While its answer is held, `state.pending.decisionId` matches and the
`DeskDecision` stays in the store lists (only `hidden` changes), so the body still draws it. If the
decision is not found and nothing is pending, the body shows "This decision is no longer open."
with a "Desk ↗" button.

- Header: Back (when `canGoBack`), Desk-tone level pill with `kindLabel`, `focusKey`, trailing
  "Desk ↗" (D8), ✕.
- Breadcrumb: when `decision.epic` is set, `QuickViewCrumb` with epic key and title (truncated, max
  210 pt) and "›". A tap drills `.ticket(QuickViewTicket(level: .epic, id: epic.id, key: epic.key,
  title: epic.title))`.
- Title (16 pt semibold); sub line "Waiting AGE · answer applies immediately", omitted when
  `oldestFiledAt` is nil.
- Undo banner when `pending?.decisionId == decision.id`: "Sent: LABEL" (the picked option label, or
  "your note" when no option) and an "Undo" button → `quickView.undo()`. `success` at 14 % over `card`,
  border `success` at 38 % (board `.undo-banner`).
- Context card: "CONTEXT" label, `brief.context.lead` when set, then the bullets (12.5 pt muted,
  "•" rows, the `DecisionDetailView.bulletRow` look). Omitted when there is no brief.
- "Why #1": shown when `recommendation?.why` is non-empty. `primary` at 10 % over `background`,
  border `primary` at 30 %, bold "Why #1:" then the text (board `.dk-rec-why`).
- Option cards, numbered from 1 in server order: full-width buttons. Every card has a 1 px border,
  whether picked or not. Unpicked: `card` fill and `border` stroke. Picked: `primary` stroke and
  `primary` at 10 % over `card`. Number box 20×20 radius 5, mono 11 pt. When picked it is `primary`
  fill with `primaryForeground` text, otherwise `background` with a `border` stroke and muted text.
  Label 13 pt medium, "Recommended" pill when `option.id == recommendation?.optionId`, consequences
  as 12 pt muted lines under the label. A tap → `setPicked(option.id, for:)`, and a second tap on
  the picked card clears it (DeskCore rule). Cards are disabled while the answer is held.
- Footer (`qv-footer`, hidden while held): `card` fill with a top border, then a one-line
  `TextField("Optional note…")` bound to `setWords`, 34 pt, 1 px border. Then "Send answer", full
  width, 38 pt, `primary` fill with `primaryForeground` text, disabled when
  `DeskCore.answerBody(decision:draft:)` is nil. It runs `Task { await quickView.send() }`.
- `state.error` shows as an `InlineErrorLine` above the footer.

### D8 — Desk deep-links switch to the Desk tab [planner-decided, H3]

`AppSession` gains `@Published var deskRequest: DeskRequest?` (`struct DeskRequest: Equatable {
let id = UUID(); let decisionId: String? }`). "Open all on Desk ↗" sets `DeskRequest(decisionId:
nil)`, and "Desk ↗" sets the decision id. Both close the sheet first. `RootTabView` observes
`session.deskRequest` and sets `selection = .desk`. `DeskListView` takes the pending request (passed in
as a binding from `RootTabView`), and when `decisionId` matches a row of its loaded list, it pushes
`DecisionDetailView` through a new `navigationDestination(item:)`. In both cases it clears the request.
When the id is not in the list, the Desk tab simply shows its list (the decision may already be
answered).

Rejected: opening `DecisionDetailView` inside the sheet (it needs a `DeskModel` and duplicates the
Quick-View); a URL scheme deep link (no scheme is registered in `project.yml`, and one would add
a new entry point).

### D9 — Action Card "Review Desk item" (A, copies Web `autopilot-action-card.tsx:130-145` and board line 1178)

Core: `EpicAction` gains `public let deskDecisionId: String?` (`desk_decision_id`, lenient trimmed,
trailing defaulted init parameter, so callers compile unchanged). `EpicActionCard` gains
`onReviewDesk: ((String) -> Void)?`. When `isHandoff && !action.settled && deskDecisionId != nil`
and the closure is set, the card draws a "Review Desk item" button (`tray` icon) under the
summary. The button is 28 pt high, `needsYou` at 14 % over `background`, 1 px `needsYou` at 38 %
border, `needsYou` 12 pt semibold text (board `.desk-qv-btn`), in a 44 pt tap frame. The card
border is unchanged (1 px). `EpicChatView` passes `onReviewDesk: { quickViewModel.open(.desk(
decisionId: $0)) }`, which opens a fresh stack (board `openDeskQV(..., true)`).

Rejected: matching the hand-off to a decision by `item_key` (two asks for one ticket share a key;
Web uses `desk_decision_id` for exactly this reason).

### D10 — Ticket key chips in Epic Chat text [planner-decided, H3]

Core: new `Chat/TicketKeyLinks.swift`. `public static let scheme = "conductor-ticket"`.
`public static func linkify(_ markdown: String) -> String` rewrites each ticket key
(`\b[A-Z][A-Z0-9]*-\d+\b`, the Web `KEY_PATTERN`) as `[KEY](conductor-ticket://KEY)`. It skips text
inside inline code spans (backticks), inside existing `[text](url)` links, and inside bare
`http(s)://` URLs. `public static func key(from url: URL) -> String?` reads it back (scheme match, key
matches the pattern).

App: `MessageText` reads a new environment value `\.ticketKeyAction: ((String) -> Void)?` (defined
in `MessageText.swift`, default nil). When it is nil, nothing changes: Coding chat, Conductor chat and
Desk keep their exact text. When set, `attributedText` gets `TicketKeyLinks.linkify(text)`. Runs
whose link has the ticket scheme get a monospaced font at the code size, `Theme.primary`
foreground, `Theme.primary` at 13 % background, and no underline. That is the board `.ticket-chip`
look, which can be drawn inside a `Text` run; a rounded border cannot, so it is a kept difference.
The `openURL` handler routes that scheme to the action and returns `.handled`. `EpicChatView`
sets `.environment(\.ticketKeyAction) { key in quickViewModel.open(.ticket(QuickViewTicket(level:
.task, id: key, key: key))) }` on its transcript.

Rejected: chips only on Action Card heads (the board draws the chip inside assistant prose, and
dropping a board element is not allowed); a custom inline layout engine (too much code for one
chip look); linkifying in every chat (Coding chat keys may name another tracker; out of scope).

### D11 — Kind and key rules (A, copies Web `epic-desk-rows.ts:39-48` and `focusKeyOf`)

Core `EpicDecisionCounts` gains `isHands(_:)` (`cardKind` `work_order` or `foreground`),
`kindLabel(_:)` ("Your hands" / "Approval" for `approval` / "Decision") and `focusKey(_:)` (first
non-empty member `itemKey`, then `projectKey`, then the first 8 characters of `id`).

### D12 — Screenshots: 3 new screens per theme (A, the existing `ui-evidence` recipe)

The fixtures (`App/UIFixtures.swift`) change as follows:

- Add `"epic": ["id": "epic-1", "key": "CND-4897", "title": "Conductor iOS UX Overhaul"]` to
  `decision` (with a `brief.context` that has bullets, a recommendation with `why` and 3 options)
  and to `decisionTwo` (approval).
- Add `/api/v1/conductor/desk/foreground` → one `foreground` row on `epic-1`. The epic-1 badge then
  reads 3.
- Make `epicOneHandoffAction` unsettled, with `"desk_decision_id": "decision-1"`.
- Add one assistant line to the epic-1 transcript fixture that names `CND-4911`.
- Add `/api/tracker/v1/items/by-key/CND-4911` (a feature with `parent_id` `epic-1`, a goal, status
  `waiting_on_you`, member key of `decision-1`, and one `blocks` link from `item-4910`),
  `/api/tracker/v1/items/epic-1`, and `/api/tracker/v1/items/item-4910` (open).
- Do not register `POST /api/v1/conductor/desk/decisions/...`. The 5 s Undo window means the
  screenshot path never posts.

`captureEpicScreens` adds the following after the `epic-chat` capture. Asserting that the Inbox
button exists also proves the toolbar badge is in `epic-chat.png`.
1. Tap the "3 decisions waiting on you for CND-4897" button, assert "Open all on Desk ↗", capture
   `epic-inbox-sheet`.
2. Tap the first row, assert "Send answer" and "Why #1:", capture `epic-desk-quickview`.
3. Tap the breadcrumb `CND-4897`, assert the "Parent" label is absent and "GOAL" is present. Tap
   "‹ Back", then close.
4. Tap the `CND-4911` chip in the transcript, assert "after CND-4910" and "Tap to answer ›",
   capture `epic-ticket-quickview`, then close.
The flow then continues as today. `ci.yml` adds the three names to the screen loop and changes
"of 55" to "of 61"; `AGENTS.md` changes 55 to 61 (two places).

## UI

### Visual Delta

Reference PNGs: the board is HTML with no committed PNGs. The board was opened and its "Epic Chat +
Quick-View" styles and script read (lines cited above). The render task compares the CI screenshots
against the board in a browser at the same theme.

- (a) Surface elevation: the nav bar stays `--sidebar` (existing `ThemeStore` appearance) and the
  badge ring is `sidebar`. The sheet surface is `--popover`, its header and footer `--card`, its
  scroll body `--background`. Cards (`dec-card`, `surface-card`, option cards) are `--card`. No
  surface is flattened. The Undo, Why #1 and Desk-button tints are opacity mixes over `card` or
  `background`, as the board's `color-mix` does.
- (b) Primitives and heights: `CompactButton` for Back, "Desk ↗" and Undo at 26 pt (board
  `.qv-back`, `.qv-open-desk`, `.undo-btn`), all in 44 pt tap frames (the existing iOS rule in
  `briefButton`). There are new primitives in `App/Chips.swift`: `CornerCountBadge`,
  `QuickViewLevelPill`, `DeskKindPill`. Uniform 1 px `Theme.border` strokes everywhere; a picked
  option only changes the stroke colour, not the width.
- (c) Legacy visuals: none removed. The Brief & Log and Sessions buttons are unchanged. Action Card
  hand-off text is unchanged; the button is added below it.

Board elements on this screen and where they go: Inbox button and badge (D1); Inbox sheet (D4);
Desk Quick-View with crumb, sub line, context, Why #1, options, note, Send, Undo, "Desk ↗" (D7);
Ticket Quick-View with crumb, status, blockers, goal, linked card (D6); Action Card button (D9);
ticket chip (D10). Composer, mode strip, context % pill and tool group already exist (earlier
parts). Roadmap and Conductor screens of the board: HARN-5398.

Kept differences (the render task lists them in `## UI evidence`):
- the ticket chip has no rounded border (D10);
- the ticket crumb opens the real parent, not always the epic (D6);
- the epic ticket shows its mode badge instead of "Planned" (D5);
- the sheet uses the native drag indicator in addition to ✕.

Render recipe: the `ui-evidence` CI job (`.github/workflows/ci.yml`, `ScreenshotTests`). Swift and
Xcode are not on the eligible build hosts, so the coder reads the PR artifact
`ios-simulator-screenshots`.

Browser behaviour: none (native SwiftUI, no web code). The `modern-web-guidance` skill does not
apply.

## Reuse

- `EpicDecisionCountStore`, `EpicDecisionCounts` (part 1): extended with `isHands`, `kindLabel`,
  `focusKey` (D11); the store is used as is.
- `QuickViewCore`, `QuickViewEntry`, `QuickViewTicket` (part 1): used as is; no API change (D5 uses
  the key-as-id rule instead of a new case).
- `DeskCore.answerBody/initialPick` (part 1 D8): used as is through `QuickViewCore` and for the Send
  enable rule.
- `EpicAction` (`Models/EpicChatModels.swift`): extended with `deskDecisionId` (D9).
- `TrackerItem`/`TrackerItemStatus`: `TrackerItemStatus` reused in `TicketItem`; `TrackerItem` left as
  is (D5).
- `ConductorAPIClient.get`, `percentEncodedSegment`, `LossyArray`, lenient decoders: reused.
- `EpicChatView` `EpicSheet` + single `.sheet(item:)`: extended with `.quickView` (D3).
- `EpicActionCard`: extended with an optional closure (D9).
- `MessageText`: extended with an opt-in environment value (D10); nil keeps every other screen
  identical.
- `Chips.swift` `SourceBadge`, `SourceBadge.epicMode`, `CompactButton`: reused; three new small
  primitives added in the same file, shared by the three bodies (A2, per agent-practices DR3).
- `DeskModel` pattern (core `onChange` → `@Published`): copied by `QuickViewModel`.
- `DecisionDetailView`: left as is. The Quick-View is a compact sheet drawn to the board, and the
  detail view is the full Desk page with steps and "Ask Conductor". Its bullet-row look is copied,
  not shared, because it is a private 6-line view.
- `AgeFormatter`, `InlineErrorLine`, `conductorErrorMessage`: reused.
- `UIFixtures` route table and `captureEpicScreens`: extended (D12).

## Risks

- R1: Three trailing toolbar items plus the principal key and title can truncate the title on small
  phones. The title already truncates at the tail (`EpicChatView.swift:136`). The Inbox button shows
  only when something waits, and the render task checks the iPhone fixture width.
- R2: `trackerItem(key:)` returns 404 for a key from another tracker or a typo in prose. The body
  shows the error line under the header with the key, which is never a wrong ticket.
- R3: The regex may linkify a non-ticket token such as `UTF-8` in prose. Mitigation: the pattern
  needs a letter-led prefix of 1+ characters and digits after the dash, and the transcript only
  links in Epic Chat. A wrong chip opens a 404 body (R2), which is harmless.
- R4: The `.environment` value must reach rows inside `CodingMessageRow.equatable()`. It is set
  once at the transcript root before rows are built and never changes for the screen's lifetime,
  so equality skipping does not hide it.
- R5: HARN-5398 also edits `ScreenshotTests.swift`, `ci.yml` and the AGENTS.md count. Those are
  text conflicts only, with no data dependency (conductor-ops DR7), so there is no block. Whichever
  lands second rebases its count.

## Tests

Unit tests only (`swift test --package-path Packages/ConductorCore`); no integration test. New
`TicketQuickViewCoreTests.swift` and `TicketKeyLinksTests.swift`; extended `ModelDecodingTests.swift`
and `EpicDecisionCountsTests.swift`. SwiftUI views have no unit tests in this repo. Their proof is
the simulator build and the `ui-evidence` screenshot test (TC-free per the plan rules; the render
task checks them).
