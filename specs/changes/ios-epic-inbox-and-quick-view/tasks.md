# Tasks: ios-epic-inbox-and-quick-view

## Test rule for this change

A TC names a behaviour that must hold: an entry point, an input and an observable result. It does
not ask for a new test function. Extend an existing test, or add a table case, before you add a
function. Unit tests only; no integration test. A SwiftUI view, fixture, CI or doc task has no TC.
Its proof is its Validation line.

Repository `Shadowsong27/conductor-ios`. Branch from `consolidation/HARN-5395-1` (it holds part 1,
HARN-5396, @ `d4d78b5`) and open one pull request against it. Read `design.md` first.

Files (27, tests included). Core, under `Packages/ConductorCore/`:
- New: `Sources/ConductorCore/Models/TicketModels.swift`,
  `Sources/ConductorCore/Desk/TicketQuickViewCore.swift`,
  `Sources/ConductorCore/Chat/TicketKeyLinks.swift`,
  `Tests/ConductorCoreTests/TicketQuickViewCoreTests.swift`,
  `Tests/ConductorCoreTests/TicketKeyLinksTests.swift`.
- Changed: `Sources/ConductorCore/Models/EpicChatModels.swift`,
  `Sources/ConductorCore/Networking/ConductorAPIClient+EpicChat.swift`,
  `Sources/ConductorCore/Desk/EpicDecisionCounts.swift`,
  `Tests/ConductorCoreTests/ModelDecodingTests.swift`,
  `Tests/ConductorCoreTests/EpicDecisionCountsTests.swift`.

App:
- New: `App/Desk/QuickViewModel.swift`, `App/Desk/QuickViewSheet.swift`,
  `App/Desk/EpicInboxBody.swift`, `App/Desk/DeskQuickViewBody.swift`,
  `App/Desk/TicketQuickViewBody.swift`.
- Changed: `App/Epic/EpicChatView.swift`, `App/Epic/EpicActionCard.swift`,
  `App/Chat/MessageText.swift`, `App/Chips.swift`, `App/AppSession.swift`,
  `App/RootTabView.swift`, `App/Desk/DeskListView.swift`, `App/UIFixtures.swift`,
  `UITests/ScreenshotTests.swift`.

CI and docs: `.github/workflows/ci.yml`, `AGENTS.md`.

Swift and Xcode are not on the build hosts, so `swift test`, the simulator build and the
screenshot job run in the PR's `macos-15` CI jobs (`ci.yml`). Read their results with `gh pr checks`.

## 1. Core models and reads

- [x] 1.1 Add `EpicAction.deskDecisionId` (`desk_decision_id`, lenient trimmed, trailing defaulted
  init parameter) (design D9).
  TC: decoding an epic action JSON with `"kind": "handoff", "desk_decision_id": "dec-1"` gives
  `deskDecisionId == "dec-1"`. Without the field, or with `""`, it gives nil (extend the existing
  epic actions decode test in `ModelDecodingTests`).
- [x] 1.2 Add `TicketItem`, `TicketLink` (`Models/TicketModels.swift`) and
  `ConductorAPIClient.trackerItem(id:)` / `trackerItem(key:)` (design D5).
  TC: decoding an `ItemByKey` JSON (`id`, `level` "feature", `key`, `title`, `status`
  "waiting_on_you", `goal`, `parent_id`, `links` with one valid and one malformed link) gives
  `status == .waitingOnYou`, `parentId` set and one link. Without `links` it gives `links == []`.
  Without `id` the decode throws (extend `ModelDecodingTests`).
  TC: `TicketQuickViewCore.load` with a ticket whose key is `CND-1` requests
  `/api/tracker/v1/items/by-key/CND-1`; with an empty key and id `i1` it requests
  `/api/tracker/v1/items/i1` (task 2.1 test, recorded `StubTransport` paths).
- [x] 1.3 Add `EpicDecisionCounts.isHands`, `kindLabel`, `focusKey` (design D11).
  TC: `kindLabel` of rows with `cardKind` `work_order`, `foreground`, `approval`, `decision` gives
  "Your hands", "Your hands", "Approval", "Decision". `focusKey` gives the first member
  `itemKey`; with no member key it gives `projectKey`; with neither it gives the id prefix of 8
  characters. One table-driven case list in `EpicDecisionCountsTests`.

## 2. Ticket Quick-View core

- [x] 2.1 Add `TicketQuickViewCore` (`load`, `blockerIds`, `linkedDecision`, `statusPill`,
  `blockerReadLimit = 5`) in `Desk/TicketQuickViewCore.swift` (design D5).
  TC: `load` of key `CND-2`, where the item has `parent_id` `e1`, a `blocks` link from `b1` into it,
  a `waits_on` link from it to `b2`, and a `blocks` link from it to `x9`: `b1` reads open and `b2`
  reads `outcome` done. The result has `parent?.id == "e1"`, `blockers.map(\.id) == ["b1"]`, and no
  read of `x9`.
  TC: `load` where the parent read answers 500 still has `item` and `blockers` set, `parent == nil`
  and `error == nil`. When the item read answers 404, `error` is set and `ticket` is kept.
  TC: `blockerIds` of an item with 7 blocker links gives 7 ids, and `load` reads only the first 5
  (recorded paths).
  TC: `linkedDecision` for a feature with key `CND-2` and store rows `d1` (member key `CND-9`),
  `d2` (member key `CND-2`) gives `d2`. With `d2` in `hidden` it gives nil. For an epic item
  `e1` and rows `d3` (epic `e2`), `d4` (epic `e1`) it gives `d4`.
  TC: `statusPill` of items (status running) → Running, (waiting_on_you) → Needs you,
  (your_hands) → Needs you, (blocked) → Blocked, (done) → Done, (outcome "done", status
  waiting_on_you) → Done, (outcome "failed") → Failed, (cancelled) → Closed, (unknown "planned")
  → Planned. One table.

## 3. Ticket key links

- [x] 3.1 Add `TicketKeyLinks` (`scheme`, `linkify`, `key(from:)`) in `Chat/TicketKeyLinks.swift`
  (design D10).
  TC: `linkify` of a text holding a bare key CND-4911, the key CND-1 inside a backtick code span,
  a markdown link whose URL ends in CND-2, and a bare https URL ending in CND-3 links only CND-4911,
  as `[CND-4911](conductor-ticket://CND-4911)`, and leaves the rest of the text byte for byte. `linkify` of `"utf-8 and A-B"` leaves the text unchanged.
  TC: `key(from: URL(string: "conductor-ticket://CND-4911"))` gives `"CND-4911"`; an `https` URL
  or `conductor-ticket://not a key` gives nil.

## 4. Shared primitives and the Quick-View model

- [x] 4.1 Add `CornerCountBadge`, `QuickViewLevelPill`, `DeskKindPill` to `App/Chips.swift` and
  `QuickViewCrumb` / `QuickViewHeader` in `App/Desk/QuickViewSheet.swift`, using theme tokens only
  (design D1, D3, Visual Delta).
  Validation: `grep -nE 'Color\((red|white|black)|#[0-9A-Fa-f]{6}|\.(red|orange|yellow|green|blue|gray)\b' App/Chips.swift App/Desk/QuickViewSheet.swift App/Desk/EpicInboxBody.swift App/Desk/DeskQuickViewBody.swift App/Desk/TicketQuickViewBody.swift`
  prints nothing; the simulator build job is green.
- [x] 4.2 Add `App/Desk/QuickViewModel.swift`: it owns the store, `QuickViewCore` and
  `TicketQuickViewCore`, publishes their states, has `open`/`drill`/`back`/`close`/`send`/`undo`/
  `flush`/`refresh`, and calls `afterAnswer` after `onAnswered`. Opening or drilling a `.ticket`
  entry starts `ticketCore.load` (design D2, D5).
  Validation: simulator build job green.

## 5. Sheets

- [x] 5.1 Add `App/Desk/QuickViewSheet.swift` (container, detents, popover background, top-entry
  switch, dismiss on empty stack) and `App/Desk/EpicInboxBody.swift` (design D3, D4).
  Validation: the `epic-inbox-sheet` screenshot (task 8.1) shows the header "· 3 waiting", three
  cards with kind pills, and the footer.
- [x] 5.2 Add `App/Desk/DeskQuickViewBody.swift`: crumb, title and sub line, Undo banner, Context,
  Why #1, numbered option cards with uniform 1 px borders, note, Send, error line, and the
  not-open state (design D7).
  Validation: the `epic-desk-quickview` screenshot shows the Recommended option picked, with a
  primary 1 px stroke and the same border width as the other cards.
- [x] 5.3 Add `App/Desk/TicketQuickViewBody.swift`: level pill, crumb, status pill or epic mode
  badge, blocker chips, Goal, linked decision card, loading and error states (design D6).
  Validation: the `epic-ticket-quickview` screenshot shows FEATURE, CND-4911, "Needs you",
  "after CND-4910", GOAL and the linked card.

## 6. Epic Chat wiring

- [x] 6.1 In `EpicChatView`: add `@StateObject` `QuickViewModel`, `@EnvironmentObject AppSession`,
  `inboxButton` first in the trailing group (shown only with badge text), `EpicSheet.quickView`,
  `close()` in `handleSheetDismiss`, refresh on `.task`, on scene active and on Inbox open,
  `flush()` on scene background, and the `\.ticketKeyAction` environment on the transcript
  (design D1, D2, D3, D10).
  Validation: the `epic-chat` screenshot shows the Inbox button with badge "3" before Brief & Log,
  and the `CND-4911` chip in the transcript.
- [x] 6.2 In `EpicActionCard`: add `onReviewDesk` and the "Review Desk item" button for an open
  hand-off with a `deskDecisionId`; `EpicChatView` passes it to `open(.desk(...))` (design D9).
  Validation: the `epic-chat` screenshot shows the button on the hand-off card.
- [x] 6.3 In `MessageText`: add the `ticketKeyAction` environment key, run linkify only when it is
  set, apply the chip look to ticket-scheme runs, and route the scheme in `openURL` (design D10).
  Validation: the `coding-thread` and `desk` screenshots are unchanged from the PR base (compare the
  two artifacts).

## 7. Desk deep-links

- [x] 7.1 Add `AppSession.deskRequest` / `DeskRequest`. `RootTabView` switches to `.desk` and
  passes the request to `DeskListView`, which pushes `DecisionDetailView` for a matching id through
  `navigationDestination(item:)` and then clears the request. "Desk ↗" and "Open all on Desk ↗" set
  it after closing the sheet (design D8).
  Validation: simulator build job green, and the existing `desk` screenshot is unchanged.

## 8. Fixtures, screenshots, CI

- [x] 8.1 Update `App/UIFixtures.swift` (epic refs on `decision`/`decisionTwo`, context bullets,
  recommendation `why`, foreground route, unsettled hand-off with `desk_decision_id`, transcript line
  naming `CND-4911`, tracker item routes) and `captureEpicScreens` (Inbox, Desk Quick-View, crumb
  and Back, ticket chip; captures `epic-inbox-sheet`, `epic-desk-quickview`,
  `epic-ticket-quickview`) (design D12).
  Validation: the `ui-evidence` job is green, and the artifact holds
  `notion-light-` and `catppuccin-frappe-` versions of the three new names.
- [x] 8.2 Add the three names to the `ci.yml` screen loop, change "of 55" to "of 61", and change
  55 to 61 in `AGENTS.md` (design D12).
  Validation: `grep -c 'epic-inbox-sheet epic-desk-quickview epic-ticket-quickview\|of 61' .github/workflows/ci.yml`
  prints 2, and `grep -c '61 named PNG\|all 61 PNG' AGENTS.md` prints 2.

## 9. Verify

- [ ] 9.1 Run `swift test --package-path Packages/ConductorCore` through the PR's CI unit job and
  the unsigned simulator build job. Both are green.
  Validation: `gh pr checks <pr>` shows the unit and build jobs passing.
- [ ] 9.2 Render and compare. Download `ios-simulator-screenshots` from the PR. Open
  `docs/design/ios-roadmap-and-decision-badge-preview.html` on the "Epic Chat + Quick-View" screen
  in notion-light and catppuccin-frappe. Compare `epic-chat`, `epic-inbox-sheet`,
  `epic-desk-quickview` and `epic-ticket-quickview` (both themes) against the board's nav bar,
  Inbox sheet, Desk sheet and ticket sheet. Fix mismatches, or list each kept difference (design
  "Kept differences"), and confirm the 5-tab bar is unchanged. Write `## UI evidence` in the PR body
  with the artifact link and that list.
  Validation: the PR body has `## UI evidence` naming all 8 PNG files and the kept differences.
