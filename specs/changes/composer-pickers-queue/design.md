## Context

All iOS facts are from `origin/main @ 893a784` (Part 1, PR #22, is merged). Server facts are from the read-only checkouts of `agentic-conductor @ d13f1f0d3` and `chat-engine-py` `origin/main`.

**Approved board:** `docs/design/ios-chat-polish-preview.html` on `main` (copied by Part 1 from `docs/ios-chat-polish-board` @ `d2fd3396`). It has no reference PNG. This plan was written from the board CSS and a headless Chrome render of the Coding Chat screen in `catppuccin-frappe`. The board covers every screen here, so no new board is needed.

Current state:

- `CodingChatThreadView.composer` (`App/Coding/CodingChatThreadView.swift:388-500`) and `EpicComposer` (`App/Epic/EpicComposer.swift`) are two copies of the same thing: a model pill, a "Hide keyboard" button, a bordered `ComposerTextField`, a Stop and a `ComposerSendButton`, on a `Theme.sidebar` strip with a 1 pt top line.
- The queued cards sit inside the transcript `LazyVStack` in both chats (`CodingChatThreadView.swift:302-318`, `EpicChatView.swift:445-460`).
- `ModelEffortSheet` (`App/Coding/ModelEffortSheet.swift`) shows a harness switch, the model cards and an effort switch in one sheet titled "Model & Effort". Three callers: Coding Chat, New Coding Chat, Epic Chat.
- `CodingChatThreadCore.removeQueued` (`CodingChatThreadCore.swift:308`) guards with `removingQueuedIds` and re-reads `GET /coding-chats/{id}/queue` on 404. `EpicChatCore.removeQueued` (`EpicChatCore.swift:340`) drops the row on 404 without a read.
- `CodingChatThreadCore.mergeQueuedIntoComposer` (`:431`) trims each part and joins queued text above the draft with `\n`. `stop()` in both cores uses it.
- `EpicChatCore.selectHarness` (`:177`) resets the model to the harness's first model.
- `FixtureTransport.send` (`App/UIFixtures.swift:16`) answers 200 with the route body for any method, and 404 for a path with no route.
- `ScreenshotTests` asserts "Hide keyboard", "Model and effort" and "Model & Effort" (`UITests/ScreenshotTests.swift:91-110`).

Server wire facts:

- `mount_queue_routes` (`agentic-conductor src/conductor/chat/queue.py:232`) registers `GET`, `PATCH` and `DELETE {base}/queue[/{message_id}]`. Conductor sessions mount it at `/api/v1/conductor/sessions/{session_id}` (`server/conductor_chat.py:2070`). `GET` answers `{"queued_messages": [...]}`; `DELETE` answers 204 (`chat-engine-py chat_engine/fastapi/queue_routes.py`). A closed session still answers `GET`.
- Conductor Web offers a started chat every `chat_ready` harness plus the chat's own harness, grouped once there are two (`frontend/src/components/chat/chat-picker.ts` `pickerBase`).

## Goals / Non-Goals

**Goals:** required changes 1, 2 and 7 of HARN-5173 in Coding Chat, New Coding Chat and Epic Chat, matching the board, with the Part 1 `ChatTextStyle` scale.

**Non-Goals:**

- Transcript, tool rows and status line (Part 1, done).
- Conductor Chat's composer. It keeps `ComposerTextField` and `ComposerSendButton`.
- Any server change. Plan/Build switch and dictation (epic guardrail).
- The PATCH queue route. The ticket's Edit is delete-then-compose, not edit-in-place.
- Epic Remove on 404 stays as it is (drop the row). Only Edit refreshes, as the ticket asks.

## Board ownership

| Board region | Owner |
|---|---|
| Queue tray, queued card (QUEUED, Edit, ✕) | This change (D4, D7) |
| Composer card, Model and Effort triggers, Stop, Send | This change (D1, D2) |
| Model sheet, Effort sheet, cache notes, grouped Epic sheet | This change (D3, D5) |
| New Coding Chat form (Model & Effort row) | This change (D6) |
| Simulated keyboard, review bar, State/Keyboard toggles | Preview only. Not built |

## Visual Delta

Each value is from `docs/design/ios-chat-polish-preview.html` CSS.

- **Surfaces.** The dock sits on `Theme.background` (page), padding 6 / 10 / 8, with no strip and no top line. The card is `Theme.card`, 1 pt `Theme.border`, 22 pt continuous radius, padding 10 / 12 / 8, shadow black 12% radius 10 y 2. On focus the border mixes 55% `Theme.primary`. Sheets stay on `Theme.popover`. Sheet rows are `Theme.card` with a `Theme.border` line; the selected row has a `Theme.primary` line and a 12% primary fill.
- **Input.** Borderless, transparent, 15 pt (`ChatTextStyle.body`), 1 to 5 lines (board max 104 pt), placeholder `Theme.mutedForeground`.
- **Toolbar.** Triggers: 30 pt capsule, `Theme.background` fill, `Theme.border` line, 13 pt medium (`control`) value, chevron. The Effort trigger prefixes a muted 12 pt "Effort". Stop: 32 pt circle, destructive 16% fill, destructive 45% line, destructive square. Send: 32 pt circle, `Theme.primary` with `Theme.primaryForeground` arrow; disabled is `Theme.accent` with a muted arrow. Each keeps a 44 pt touch area.
- **Queue tray.** Gap 5. Card: `Theme.card`, dashed 1 pt `Theme.border`, 12 pt radius, padding 7 / 10. `QUEUED` 11 pt mono semibold in `Theme.needsYou` (`badge`), text 13 pt `Theme.foreground` on one line with a tail ellipsis. Edit: 28 pt high, 12 pt semibold, `Theme.background` fill, `Theme.border` line, radius 6. ✕: 28 × 28, muted.
- **Sheets.** Drag handle, title 16 pt semibold, "Done" 13 pt semibold primary. Group heading: 11 pt mono semibold uppercase muted. Row: min 42 pt, 15 pt medium, ✓ in primary when selected. The cache note sits above the rows: 13 pt, radius 8, warning (`Theme.needsYou`) 10% fill and 45% line for Model; `Theme.success` for Effort.
- **New Coding Chat.** Section header "Model & Effort". Two 42 pt buttons on `Theme.card` with a `Theme.border` line and radius 8: a muted 12 pt label ("Model", "Effort"), the value, a chevron.
- **Remove (legacy visuals).** The `Theme.sidebar` composer strip and its top line, the bordered 18 pt `ComposerTextField` in these two chats, the "Hide keyboard" button, the `ModelPill` with the effort tag, the Epic `harness · model · effort` mono pill, the combined "Model & Effort" sheet with its harness switch and effort switch, the queued cards inside the transcript, and the two queued-card styles (`.icon`, `.text`).

## Decisions

### D1 [planner-decided, H3] One composer dock in `App/Chat`

New `App/Chat/ChatComposerDock.swift` holds `ChatComposerDock`: the queue tray above the composer card. Inputs: text binding, placeholder, a `FocusState<Bool>.Binding`, `isRunning`, `isStopping`, `canSend`, `onSend`, `onStop`, the queued messages with `removingIds`, `onEdit` and `onRemove`, and the two trigger views. `CodingChatThreadView` and `EpicChatView` both use it. `EpicComposer.swift` and the private composer views in `CodingChatThreadView` (`controlsBar`, `composerRow`, `hideKeyboardButton`, `stopButton`, `ModelPill`) are deleted.

- The input is `TextField(axis: .vertical)` with `.lineLimit(1...5)`. The accessibility identifiers `coding-composer` and `epic-composer` stay, passed in.
- The error line, the "This chat is closed." line, the Autopilot-not-ready line and the "Open active session" button stay above or instead of the dock, as today.
- Rejected: extending `ComposerTextField`, because Conductor Chat keeps its bordered field and the two styles would share nothing but the binding. Rejected: keeping two composers, because they drift (Finding from HARN-5180).

### D2 [planner-decided, H3] Keyboard dismissal

The "Hide keyboard" button goes. Both transcripts already have `.scrollDismissesKeyboard(.interactively)` and a tap gesture that clears focus. The UI test drops its "Hide keyboard" checks and instead taps the transcript to dismiss.

### D3 [planner-decided, H3] One picker trigger and one picker sheet

New `App/Chat/ChatPicker.swift` holds:

- `ChatPickerTrigger(label: String?, value: String, size: .composer | .form, action:)`. `.composer` is the 30 pt capsule; `.form` is the 42 pt full-width button. Its accessibility label is the label ("Model", "Effort") and its value is the value.
- `ChatPickerSheet(title:, note: ChatPickerNote?, groups: [ChatPickerGroup], selectedId:, onPick:)`. A group has an optional heading and rows (`id`, `title`). A tap calls `onPick(id)` and then `dismiss()`. "Done" also dismisses. Detents `.medium, .large`. `ChatPickerNote` is `.dropsCache` (warning) or `.keepsCache` (success), with the two exact ticket texts.

`ModelEffortSheet.swift` is deleted. `CodingHarness.displayName` moves unchanged to new `App/Coding/CodingHarness+Display.swift`, beside a new `shortName` (claude → "Claude", others = `displayName`) for the Epic trigger. Efforts show capitalised ("High"), as today's `displayEffort`.

When the picked model offers no effort, the Effort trigger is hidden. When there are no models, the Model trigger shows "Model" and is disabled. Rejected: a disabled "Effort —" trigger, because it is a control that does nothing.

### D4 [planner-decided, H3] Queue tray above the card

The tray is a `ScrollView` capped at 156 pt (about three cards), so a long queue does not cover the transcript above the keyboard. It shows only while there are queued messages. The transcript drops its queued cards, and `queuedCount` leaves the scroll triggers (`CodingScrollTrigger`, Epic `scrollTrigger`). `QueuedMessageCard` gets one style matching the board; `RemoveStyle` goes. It takes `isBusy`, `onEdit`, `onRemove`; Edit and ✕ are disabled while `isBusy`. Accessibility labels "Edit queued message" and "Remove queued message".

### D5 [planner-decided, H3] Grouped model choices live in ConductorCore

New `Chat/ChatModelChoices.swift`:

- `public struct ChatModelGroup: Equatable { harness: CodingHarness; models: [CodingModelOption] }`.
- `ChatModelChoices.epicGroups(options: CodingChatOptions?, pickHarness: String?) -> [ChatModelGroup]`: every `chatReady` harness in server order, plus the pick's own harness when the options list it and it is not ready, appended last (Conductor Web `pickerBase`). Harnesses with no models are left out.
- `ChatModelChoices.efforts(options:, harness:, model:) -> [String]`.

Epic Chat draws one heading per group when there are two or more groups, and its trigger then reads `<shortName> · <model>`. With one group it is a flat list and the trigger reads `<model>`. Row ids are `<harness>/<model>`.

`EpicChatCore.selectHarness` is replaced by `selectChoice(harness: CodingHarness, model: String)`. It sets both, keeps the current effort when the new model offers it (else the existing `defaultEffort` rule: medium, then first), and sets `hasChangedPick`. The old `fallbackHarness` code in `EpicChatView` is deleted: a pick always names its harness. The Epic Effort sheet lists `efforts(options, pick.harness ?? options.defaultHarness, pick.model)`.

Coding Chat stays flat: its harness is fixed per chat, so its Model sheet lists the chat harness's models only.

Rejected: offering every harness, chat-ready or not, as Conductor Web does on a new chat. The ticket says "when more than one harness is chat-ready", and Epic Chat today offers only ready harnesses.

### D6 [planner-decided, H3] New Coding Chat: an equal row

The form's "Model and effort" row becomes a "Model & Effort" section with two `.form` triggers of equal width. The board draws Effort at `flex: 0.78`; the ticket asks for "two controls of the same style, side by side" and the HARN-5180 findings flag the gap. Equal widths win; state it as a kept difference in `## UI evidence`. The Worktree switch stays though the board does not draw it. No cache note (a new chat has no cache). The note line "The server picks the model…" stays for empty options.

### D7 [planner-decided, H3] Race-safe Edit in both cores

New `public func editQueued(id: String) async -> Bool` on `CodingChatThreadCore` and `EpicChatCore`. It returns true when text was added, so the view focuses the composer.

1. Return false when the id is in `removingQueuedIds` (the same guard as Remove blocks a double tap), or when the row is not in `queuedMessages`. Epic also returns false on a past session or no session.
2. Read the row's text, insert the id in `removingQueuedIds`, clear `error`.
3. `DELETE` the item.
4. **Success:** remove the row. Then read `composerText` (after the await, so text typed meanwhile is kept) and set it to `mergeQueuedIntoComposer(queued: [text], current: composerText)`. Return true.
5. **404:** re-read the queue (`codingChatQueue` / new `conductorSessionQueue`) and replace `queuedMessages`. Add nothing. A failed re-read sets `error`. Return false. This covers a Stop that took the queue first: Stop already merged the text, so it is not added twice.
6. **Other failure:** set `error`, keep the row and the composer. Return false.
7. Cancellation returns false with no change.

`mergeQueuedIntoComposer` becomes `public` only if the App needs it; it does not, so it stays internal. Rejected: PATCH-ing in place, because the ticket defines Edit as delete-then-compose, and a sent edit must not race the flush.

New `ConductorAPIClient.conductorSessionQueue(sessionId:) -> [CodingQueuedMessage]` in `ConductorAPIClient+EpicChat.swift` reads `GET /api/v1/conductor/sessions/{id}/queue`. It decodes with the existing `CodingQueueResponse` (`ConductorAPIClient.swift:819`), whose `private` becomes internal.

### D8 [planner-decided, H3] "Started" decides the cache note

Each core state gets `isStarted`: Coding is `!messages.isEmpty || pendingText != nil || hasTurnRunning`; Epic is `session != nil && (!messages.isEmpty || turnInProgress || pendingText != nil)`. A started chat shows the note; New Coding Chat never does. It is a one-line computed property with no TC; the screenshots show it.

### D9 [planner-decided, H3] Fixtures and screenshots

- Fixture route `"/api/v1/coding-chats/chat-2/queue/queued-1"` answers `{}`. `FixtureTransport` answers 200 for any method on a known path, and `performNoContent` only checks the status, so the DELETE succeeds.
- New screens (each in `notion-light` and `catppuccin-frappe`):
  - `code-sheet-new`: tap "＋ New Chat", wait for the Model trigger, capture, Cancel.
  - `coding-effort-sheet`: chat-1, after `coding-model-sheet`.
  - `coding-queue-edited`: chat-2, after `coding-thread-queued`, tap "Edit queued message"; QUEUED is gone and the composer holds the text with the keyboard up.
  - `epic-model-sheet`: epic-1, after `epic-chat`; the autopilot fixture has two ready harnesses (claude, codex), so the sheet is grouped.
- `coding-model-sheet` now waits for the sheet's identifier `chat-picker-model` and the cache note text, not "Model & Effort". `coding-thread`, `coding-thread-live`, `coding-thread-queued`, `epic-chat`, `epic-chat-live` now show the new composer card.
- The total goes from 47 to 55 in `ci.yml` (the screen list and the "of 47" line) and `AGENTS.md`.

Modern web guidance does not apply: this is native SwiftUI.

## Reuse

Searched `origin/main` for `ComposerTextField`, `ComposerSendButton`, `ModelEffortSheet`, `ModelPill`, `EpicComposer`, `QueuedMessageCard`, `removeQueued`, `mergeQueuedIntoComposer`, `selectHarness`, `defaultEffort`, `codingChatQueue`, `SegmentedSwitcher`, `CompactButton`.

- `EpicComposer`, the private composer in `CodingChatThreadView`, `ModelPill`: replaced by `ChatComposerDock` and `ChatPickerTrigger` (D1, D3). One shared primitive across the two sibling chat views in the same repo.
- `ModelEffortSheet`: replaced by `ChatPickerSheet` (D3). `CodingHarness.displayName`: moved, unchanged.
- `ComposerTextField`, `ComposerSendButton`: left as they are for Conductor Chat (`ChatThreadView.swift:172`).
- `QueuedMessageCard`: refactored to one board style (D4).
- `CodingChatThreadCore.mergeQueuedIntoComposer`, `removingQueuedIds`, `codingChatQueue`, `isNotFound`: reused by `editQueued` (D7).
- `EpicChatCore.selectHarness`: replaced by `selectChoice` (D5). `EpicChatCore.defaultEffort`, `CodingChatThreadCore.selectModel/selectEffort`, `CodingChatDraft.selectModel/selectEffort`: reused.
- `CodingQueueResponse`: reused for the Epic queue read (D7).
- `SegmentedSwitcher`, `CompactButton`: no longer used by the sheet or the card; left as they are for other screens.

## Risks / Trade-offs

- **R1** `swift` and Xcode are not on the Linux hosts -> the CI jobs `macos` (unit tests, simulator build) and `ui-evidence` are the proof. Push early and read them.
- **R2** `TextField(axis: .vertical)` inside a 22 pt card can jump when the keyboard rises -> the dock stays in the `VStack` below the transcript, as today, so SwiftUI's keyboard avoidance moves it. Check `coding-queue-edited`, which has the keyboard up.
- **R3** A `.sheet` that dismisses itself on pick and a second `.sheet` on the same view can race in SwiftUI -> Coding Chat uses one `.sheet(item:)` with a `model | effort` enum, as Epic Chat's `EpicSheet` does; add `.effort` to `EpicSheet`.
- **R4** `ui-evidence` can fail once in Simulator automation (`testUnselectedTabsRepaintNavigationBarsAfterThemeSwitch`) -> not part of this change; re-run once and say so in the PR.
- **R5** The XCUITest focus check after Edit can be flaky -> assert the composer's value contains the text and `app.keyboards.count > 0` with a wait.
