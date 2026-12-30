## Why

HARN-5173 asks for seven chat changes against an approved board. Part 1 (HARN-5180, PR #22) shipped the type scale, transcript, tool steps and status line. This is Part 2 (HARN-5185). It ships the last three: the composer, the Model and Effort controls, and the editable queue.

Today Coding Chat and Epic Chat each have their own composer on a sidebar strip, with a "Hide keyboard" button. One combined "Model & Effort" sheet holds both choices. A queued message can only be removed, not edited.

## What Changes

- **Composer (required change 1).** One shared floating card in `App/Chat` replaces the composer in `CodingChatThreadView` and `EpicComposer`. It has a borderless multi-line 15 pt input on top and a toolbar at the bottom: Model and Effort on the left, Stop (only while running) and Send on the right. The sidebar strip, the top line and the "Hide keyboard" button go. The queue tray moves out of the transcript and sits directly above the card, with a height limit. Conductor Chat keeps its own composer.
- **Model and Effort (required change 2).** Two triggers of the same style, side by side, in Coding Chat, New Coding Chat and Epic Chat. Each opens its own sheet, and one tap picks and closes. `ModelEffortSheet` is deleted. On a started chat the Model sheet and the Effort sheet each show the board's cache note. A new chat shows no note. Epic Chat groups models under harness headings when more than one harness is offered, and its trigger then reads `Claude · Opus 4.6`.
- **Editable queue (required change 7).** The queued card gets Edit beside Remove, in both chats. Edit deletes the item on the server first. Then it puts the item's text above any text already in the composer and focuses the composer. On 404 it refreshes the queue and adds nothing.
- Epic Chat gets a client call for `GET /api/v1/conductor/sessions/{id}/queue`, which the server already serves.
- The screenshot job adds four screens in each theme: New Coding Chat, the Effort sheet, the composer after Edit, and the grouped Epic Model sheet. The total goes from 47 to 55.

## Impact

- `Packages/ConductorCore`: `CodingChatThreadCore`, `EpicChatCore`, the Epic API client, and a new `Chat/ChatModelChoices.swift`, with their tests.
- `App/Chat`: two new shared views (composer dock, picker trigger and sheet).
- `App/Coding`: `CodingChatThreadView`, `CodingChatThreadModel`, `NewCodingChatSheet`, `QueuedMessageCard`. `ModelEffortSheet.swift` is deleted; `CodingHarness.displayName` moves to a new file.
- `App/Epic`: `EpicChatView`, `EpicChatModel`. `EpicComposer.swift` is deleted.
- `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`: the screenshot count goes from 47 to 55.
- No server change.
