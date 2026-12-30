## Why

HARN-5173 asks for seven chat changes against an approved board. Part 1 (HARN-5180, PR #22) shipped the type scale, transcript, tool steps and status line. This is Part 2 (HARN-5185). It ships the last three: the composer, the Model and Effort controls, and the editable queue.

Today Coding Chat and Epic Chat each have their own composer on a sidebar strip, with a "Hide keyboard" button. One combined "Model & Effort" sheet holds both choices. A queued message can only be removed, not edited.

**Re-plan (2026-12-30).** PR #23 (`feat/harn-5185-composer-pickers-queue`, head `7b6a7df`) holds all of the above, but used up its five coder rounds without becoming merge-ready. The review check `conductor-review` is Medium on one finding: `App/Chat/ChatComposerDock.swift:120` sets the composer card's side inset to 8 pt, while the board (`.claude-composer { padding: 10px 12px 8px }`) and this design say 12 pt. Commit `7b6a7df` narrowed it to stop model names being cut off (`Clau…nnet`, `cla…pus` in the `03e7183` screenshots), and nobody checked the result. `macos` and `ui-evidence` never ran on that head. The epic owner asked for a re-plan: keep PR #23 and its work, restore 12 pt, make both picker values fit inside that layout without hiding Effort, keep the separate tap and swipe tests, and tick the render task only after green CI, a clean review, and Light/Dark screenshots compared with the board.

## What Changes

- **Composer (required change 1).** One shared floating card in `App/Chat` replaces the composer in `CodingChatThreadView` and `EpicComposer`. It has a borderless multi-line 15 pt input on top and a toolbar at the bottom: Model and Effort on the left, Stop (only while running) and Send on the right. The sidebar strip, the top line and the "Hide keyboard" button go. The queue tray moves out of the transcript and sits directly above the card, with a height limit. Conductor Chat keeps its own composer.
- **Model and Effort (required change 2).** Two triggers of the same style, side by side, in Coding Chat, New Coding Chat and Epic Chat. Each opens its own sheet, and one tap picks and closes. `ModelEffortSheet` is deleted. On a started chat the Model sheet and the Effort sheet each show the board's cache note. A new chat shows no note. Epic Chat groups models under harness headings when more than one harness is offered, and its trigger then reads `Claude · Opus 4.6`.
- **Editable queue (required change 7).** The queued card gets Edit beside Remove, in both chats. Edit deletes the item on the server first. Then it puts the item's text above any text already in the composer and focuses the composer. On 404 it refreshes the queue and adds nothing.
- Epic Chat gets a client call for `GET /api/v1/conductor/sessions/{id}/queue`, which the server already serves.
- **Re-plan fix-up (D10, D11).** The composer card goes back to 12 pt side insets. Toolbar widths come from the board: Stop and Send take 32 pt in the row plus a 3 pt hit margin on each side, the gaps are 6 and 8 pt, and the trigger padding is 9 pt. The Effort trigger keeps its full size and is never hidden. The Model value keeps the fixed 13 pt size and is cut off at the end only when it really does not fit, as on the board. A UI test checks the 12 pt inset and that both triggers sit clear of Stop in running Coding Chat and running Epic Chat.
- The screenshot job adds four screens in each theme: New Coding Chat, the Effort sheet, the composer after Edit, and the grouped Epic Model sheet. The total goes from 47 to 55.

## Impact

- `Packages/ConductorCore`: `CodingChatThreadCore`, `EpicChatCore`, the Epic API client, and a new `Chat/ChatModelChoices.swift`, with their tests.
- `App/Chat`: two new shared views (composer dock, picker trigger and sheet).
- `App/Coding`: `CodingChatThreadView`, `CodingChatThreadModel`, `NewCodingChatSheet`, `QueuedMessageCard`. `ModelEffortSheet.swift` is deleted; `CodingHarness.displayName` moves to a new file.
- `App/Epic`: `EpicChatView`, `EpicChatModel`. `EpicComposer.swift` is deleted.
- `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`: the screenshot count goes from 47 to 55.
- Re-plan fix-up: `App/Chat/ChatComposerDock.swift`, `App/Chat/ChatPicker.swift`, `UITests/ScreenshotTests.swift`, all already in PR #23. The file count stays at 23.
- No server change.
