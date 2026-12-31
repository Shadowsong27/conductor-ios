# Proposal: ios-epic-inbox-and-quick-view

Ticket HARN-5397 (part 2 of 3 of HARN-5394, required changes 4 and 5, UI side). Repository
`Shadowsong27/conductor-ios`. One pull request against `consolidation/HARN-5395-1`.

## Why

Part 1 (HARN-5396, merged into `consolidation/HARN-5395-1` @ `d4d78b5`) added the tested data
layer: `EpicDecisionCountStore` (per-epic open human decisions, `99+` badge text, hide/unhide while
an answer is held) and `QuickViewCore` (Inbox → Desk → ticket stack, 5-second Undo, refresh hook).
No screen uses them yet. On iOS today:

- The Epic Chat nav bar (`App/Epic/EpicChatView.swift:82-89` @ `d4d78b5`) has only Brief & Log and
  Sessions. The operator cannot see, from the chat, that a decision for this epic waits on them.
  Web shows an Inbox button with a corner count (`frontend/src/components/autopilot/autopilot-chat-toolbar.tsx:118`,
  `epic-desk-popover.tsx`, HARN-5336).
- A hand-off Action Card (`App/Epic/EpicActionCard.swift`) says "Passed X to your Desk" and offers
  no way to answer it. Web opens the Desk Quick-View from the card
  (`autopilot-action-card.tsx:130-145`, HARN-5307).
- Ticket keys in the Epic Chat are plain text. Web opens a Ticket Quick-View from a ticket link
  (`frontend/src/lib/ticket-quick-view.ts`, HARN-5279).
- `EpicAction` does not decode `desk_decision_id`, which the server sends on hand-off actions
  (`agentic-conductor` `src/conductor/orchestration/autopilot_actions.py:149`), and the client has
  no tracker item read (`GET /api/tracker/v1/items/{id}`, `/items/by-key/{key}`) for a ticket body.

The approved board `docs/design/ios-roadmap-and-decision-badge-preview.html` ("Epic Chat +
Quick-View" screen, board commit `17f628d9d57b355b44f06d8e3596c1104ed1394b`) draws all of it.

## What Changes

- Epic Chat nav bar: an Inbox icon button before Brief & Log, with an amber monospaced corner badge
  from `EpicDecisionCountStore` (`99+` cap). The button is hidden when the epic has 0 open human
  items, as the board and Web do.
- Inbox sheet: header (Desk level pill, epic key, "· N waiting", close), one card per open human
  item (key, kind pill Decision / Your hands / Approval, relative age, 2-line title), empty state
  "All caught up for KEY.", footer "Open all on Desk ↗".
- Desk Decision Quick-View in the same sheet stack: Back, kind pill, key, "Desk ↗", close; parent
  epic breadcrumb (opens the epic Ticket Quick-View); title; "Waiting AGE" line; Context bullets;
  "Why #1" rationale; numbered selectable option cards (uniform 1px borders, Recommended pill);
  optional note; Send answer; green Undo banner while the answer is held.
- Ticket Quick-View in the same stack: Back, level pill, key, close; parent breadcrumb; title; status
  pill and open blocker chips; Goal; the linked open Desk decision card that drills into the Desk
  Quick-View.
- Action Card: a "Review Desk item" button on an open hand-off card with a `desk_decision_id`.
- Ticket keys in Epic Chat assistant text render as tappable chips that open the Ticket Quick-View.
- "Desk ↗" and "Open all on Desk ↗" switch to the Desk tab ("Desk ↗" also opens that decision).
- Sending an answer drops every count at once; the post refreshes the store and the Desk tab badge.
  A held answer is posted when the app goes to the background.
- Core: `EpicAction.deskDecisionId`; `TicketItem` + `ConductorAPIClient.trackerItem(id:)` /
  `trackerItem(key:)`; `TicketQuickViewCore` (item, parent, open blockers, linked decision, status
  pill); `TicketKeyLinks.linkify`; `EpicDecisionCounts.kindLabel` / `focusKey`.
- Fixtures and screenshot test: 3 new screens per theme (Inbox sheet, Desk Quick-View, Ticket
  Quick-View); the toolbar badge shows in the existing `epic-chat` screen. 55 → 61 PNG files.

## Impact

- Code: `App/Epic`, `App/Desk`, `App/Chat/MessageText.swift`, `App/Chips.swift`, `App/AppSession.swift`,
  `App/RootTabView.swift`, `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`; `Packages/ConductorCore`
  (2 new sources, 3 edited sources, tests). 27 files in all.
- CI / docs: `.github/workflows/ci.yml` screen list and count, `AGENTS.md` count (61).
- Behaviour: new controls on Epic Chat only. The 5-tab bar, theme tokens and 1px borders stay as they are.
  The Desk tab's own list and answer flow stay as they are.
- Server: no change. Every read already exists on `agentic-conductor` `origin/main` @ `e077ed748`.
- Left out: Mobile Roadmap, project switcher, mode filter chips, Conductor tab grouping and per-row
  badges (HARN-5398); a Quick-View on any screen other than Epic Chat; Desk tab badge from the store
  (it keeps `MobileSummary.counts.deskWaiting`).
