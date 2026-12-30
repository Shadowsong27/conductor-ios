# Tasks: composer-pickers-queue

<!-- opsx:tdd-header:begin -->
## Test rule for this change

A test case (TC) in this file names a behaviour that must hold. It is not a request for a new test function.

1. Before you write a test, find the tests that already drive the same code. Extend one, or add a parametrize row.
2. Write a new test function only for a behaviour that no existing test fails on.
3. See each new test fail without your change. A test that passes before the change proves nothing.
4. Cover every TC: with a new test, with an extended test, or with a note under the task, `covered by <test name>`.
5. State two numbers in the pull request: new unit test functions and added source lines. Above 5 new tests and above 1 test for each 10 added source lines, state the reason.
6. A task on a Makefile, a prompt, a document, a preset or a migration gets no unit test. Its proof is the command in its Validation line, run and quoted in the pull request.

The `testing` context has the full rules. It wins over any other test instruction in this file.
<!-- opsx:tdd-header:end -->

<!-- opsx:repos-table:begin -->
## Repositories & Branches

| Repo | Path | Branch | Role |
|------|------|--------|------|
| `conductor-ios` | `the prepared workspace` | `feat/harn-5185-composer-pickers-queue` | Code changes — ConductorCore edit flow and model choices, shared composer and pickers, three chat screens, fixtures, screenshots, CI count and docs |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the queue routes and the Conductor Web picker rule |
| `chat-engine-py` | `read-only sibling checkout` | `main` | Not involved — source of the queue route wire shape |
<!-- opsx:repos-table:end -->


Part 2 of 2 for HARN-5180 (ticket HARN-5185). Read `design.md` first.

**Re-plan (2026-12-30).** Tasks 1.1 to 4.2 are built on PR #23 (`feat/harn-5185-composer-pickers-queue`, head `7b6a7df`) and stay ticked. Keep that branch and that PR: add commits, never force-push, never open a new PR. The work left is phase 5 (the 12 pt inset and the picker widths, design D10 and D11) and phase 6 (CI, review and render check, which was 4.3). Coder rounds are spent, so read CI on each pushed head before reporting (R7). Part 1 is merged; do not change the transcript, tool rows or status line here.

Files (23, two of them deleted; the re-plan adds none): ConductorCore `Chat/CodingChatThreadCore.swift`, `Chat/EpicChatCore.swift`, new `Chat/ChatModelChoices.swift`, `Networking/ConductorAPIClient.swift`, `Networking/ConductorAPIClient+EpicChat.swift`; tests `CodingChatThreadCoreTests`, `EpicChatCoreTests`, new `ChatModelChoicesTests`; app new `App/Chat/ChatComposerDock.swift`, new `App/Chat/ChatPicker.swift`, new `App/Coding/CodingHarness+Display.swift`, deleted `App/Coding/ModelEffortSheet.swift`, `App/Coding/QueuedMessageCard.swift`, `App/Coding/CodingChatThreadView.swift`, `App/Coding/CodingChatThreadModel.swift`, `App/Coding/NewCodingChatSheet.swift`, deleted `App/Epic/EpicComposer.swift`, `App/Epic/EpicChatView.swift`, `App/Epic/EpicChatModel.swift`; `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`.

`swift` and Xcode may be missing on the build host. Then the CI jobs `macos` and `ui-evidence` are the proof (R1).

## 1. ConductorCore: Edit, grouped choices, harness-and-model pick

<!-- opsx:phase-summary:1:begin -->
**Goal**: Put the race-safe Edit and the grouping rule in the pure Swift package, where they are unit tested.
**Input**: origin/main @ 893a784; design D5, D7, D8
**Output**: editQueued on both cores, conductorSessionQueue, ChatModelChoices, selectChoice
**Validation**: swift test --package-path Packages/ConductorCore exits 0, locally or in the CI job macos
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add `editQueued(id:) async -> Bool` to `CodingChatThreadCore`, and `isStarted` to its state (D7, D8).
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: The class passes, with the new edit cases
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Note**: Extend testRemoveQueuedDeletesRereadsOn404AndSetsErrorOnFailure's fixtures; isStarted gets no TC (design D8).
  - **Test Cases (behaviours to cover):**
    - TC1: queue [q1 'fix tests'], composer 'draft'; editQueued('q1') with DELETE 204, and setComposerText('typed later') called while the DELETE is in flight (ControlledTransport) → returns true, queuedMessages empty, composerText 'fix tests\ntyped later'; with an empty composer → composerText 'fix tests'
    - TC2: editQueued('q1') with DELETE 404, then GET /coding-chats/{id}/queue answering [] → returns false, queuedMessages [], composerText unchanged, error nil; the GET answering 500 → error set
    - TC3: editQueued('q1') with DELETE 500 → returns false, row and composerText unchanged, error set; a second editQueued('q1') while the first is in flight → returns false and sends no second DELETE
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `conductorSessionQueue(sessionId:)` to the Epic API client, reusing `CodingQueueResponse` (make it internal). Add `editQueued(id:) async -> Bool` and `isStarted` to `EpicChatCore` (D7, D8).
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter EpicChatCoreTests
  - **Expected Output**: The class passes, with the new edit cases
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: loaded snapshot with session s1 and queue [q1 'also capture'], composer 'draft'; editQueued('q1') with DELETE 204 → returns true, queue empty, composerText 'also capture\ndraft', DELETE path /api/v1/conductor/sessions/s1/queue/q1
    - TC2: editQueued('q1') with DELETE 404, then GET /api/v1/conductor/sessions/s1/queue answering {"queued_messages":[]} → returns false, queue [], composerText unchanged; DELETE 500 → returns false, row kept, error set
    - TC3: removeQueued on 404 still drops the row without a GET → covered by testTC8RemoveQueuedRemovesLocalRowAndTreats404AsRemoved (unchanged)
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add `Chat/ChatModelChoices.swift` with `ChatModelGroup`, `epicGroups` and `efforts` (D5).
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ChatModelChoicesTests
  - **Expected Output**: The new class passes
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: epicGroups for options [claude ready, codex ready, agy not ready] with pick harness claude → groups [claude, codex] in server order; pick harness agy → [claude, codex, agy]; pick harness nil or not in options → ready harnesses only; a ready harness with no models → left out
    - TC2: efforts(options, harness: claude, model: opus) → that model's efforts; an unknown harness or model → []
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Replace `EpicChatCore.selectHarness` with `selectChoice(harness:model:)` (D5).
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter EpicChatCoreTests
  - **Expected Output**: The class passes
  - **Validation**: Zero failures, locally or in the CI job macos
  - **Test Cases (behaviours to cover):**
    - TC1: pick claude/sonnet/high; selectChoice(harness: codex, model: gpt-fixture) offering [low, medium, high] → pick codex/gpt-fixture/high, hasChangedPick true; offering [low, medium] → effort medium; offering [low] → effort low
<!-- opsx:tdd:1.4:end -->

## 2. Shared composer, picker and queued card

<!-- opsx:phase-summary:2:begin -->
**Goal**: Build the shared views the three screens use.
**Input**: Phase 1; design D1, D3, D4 and Visual Delta
**Output**: ChatComposerDock, ChatPickerTrigger, ChatPickerSheet, the new QueuedMessageCard; ModelEffortSheet deleted
**Validation**: The unsigned simulator build in the CI job macos succeeds
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `App/Chat/ChatPicker.swift` with `ChatPickerTrigger`, `ChatPickerSheet` and `ChatPickerNote` (D3, Visual Delta). Move `CodingHarness.displayName` to `App/Coding/CodingHarness+Display.swift` and add `shortName`. Delete `App/Coding/ModelEffortSheet.swift`.
- [x] 2.2 Rewrite `QueuedMessageCard` to the board's one style with Edit and ✕ (D4, Visual Delta).
- [x] 2.3 Add `App/Chat/ChatComposerDock.swift`: the capped queue tray above the floating composer card (D1, D4, Visual Delta).

## 3. Wire the three screens

<!-- opsx:phase-summary:3:begin -->
**Goal**: Replace the old composers and the combined sheet in Coding Chat, Epic Chat and New Coding Chat.
**Input**: Phases 1 and 2
**Output**: All three screens use the shared views; EpicComposer deleted
**Validation**: The unsigned simulator build succeeds; no reference to ModelEffortSheet, EpicComposer or Hide keyboard remains in App/
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Coding Chat: use `ChatComposerDock`; delete the old composer views and `ModelPill`; drop the queued cards and `queuedCount` from the transcript; one `.sheet(item:)` for Model and Effort with the cache notes when `isStarted`; add `editQueued` to `CodingChatThreadModel` and focus the composer when it returns true (D1-D4, D7, D8, R3).
- [x] 3.2 Epic Chat: use `ChatComposerDock`; delete `App/Epic/EpicComposer.swift` and the `fallbackHarness` code; add `.effort` to `EpicSheet`; grouped Model sheet and `shortName · model` trigger when there are two or more groups; pass `editQueued` and `selectChoice` through `EpicChatModel` (D1-D5, D7, D8).
- [x] 3.3 New Coding Chat: a "Model & Effort" section with two equal `.form` triggers that open the two sheets with no note; keep the Worktree switch (D6).

## 4. Fixtures and screenshots

<!-- opsx:phase-summary:4:begin -->
**Goal**: Prove the screens in light and dark and compare them with the board.
**Input**: Phase 3
**Output**: 55 screenshots
**Validation**: ui-evidence green with 55 PNG files
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add the fixture route for the chat-2 queue DELETE. In `ScreenshotTests`, drop the "Hide keyboard", "Model and effort" and "Model & Effort" checks, and add `code-sheet-new`, `coding-effort-sheet`, `coding-queue-edited` and `epic-model-sheet` (D2, D9, R5).
<!-- opsx:tdd:4.1:begin -->
  - **Input**: The CI job ui-evidence (ScreenshotTests in the iOS Simulator)
  - **Expected Output**: UI tests pass and every listed PNG is written
  - **Validation**: ui-evidence check green; artifact ios-simulator-screenshots has 55 PNG files
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Raise the screenshot count from 47 to 55 in `.github/workflows/ci.yml` (screen list and the "of 47" line) and `AGENTS.md` (D9).
<!-- opsx:tdd:4.2:begin -->
  - **Input**: grep -n '55' .github/workflows/ci.yml AGENTS.md; grep -c '47' AGENTS.md
  - **Expected Output**: ci.yml lists the four new screens and prints 'of 55'; AGENTS.md says 55
  - **Validation**: The ui-evidence job reports 'Screenshots written: 55 of 55'
<!-- opsx:tdd:4.2:end -->
## 5. Re-plan fix-up: 12 pt insets and full picker values

<!-- opsx:phase-summary:5:begin -->
**Goal**: Close the open Medium review finding inside the board's layout, with no design waiver.
**Input**: PR #23 head 7b6a7df; design D10, D11, R6
**Output**: 12 pt card insets, a toolbar sized from the board, a UI check on the running state
**Validation**: macos and ui-evidence green on the pushed head; conductor-review has no finding
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 In `App/Chat/ChatComposerDock.swift`, set the card back to `.padding(.horizontal, 12)`. Rebuild the toolbar row as D10 step 2 says: gaps 5 / 6 / 0, `.padding(.trailing, -3)`, and Stop and Send as 32 pt circles in 38 × 44 hit frames. In `App/Chat/ChatPicker.swift` `composerBody`, set the padding to 9, drop `.minimumScaleFactor`, and use `.truncationMode(.tail)`. Give the Effort trigger `.fixedSize()` in the dock's controls (D10 steps 3 and 4).
<!-- opsx:tdd:5.1:begin -->
  - **Input**: the CI job macos (unsigned simulator build) and the screenshots `coding-thread-live` and `epic-chat-live`
  - **Expected Output**: The build succeeds; both screenshots show the 12 pt inset and full values (`gemini-4-neon` or `claude-sonnet`, `Claude · sonnet`, `Medium` or `High`) with no ellipsis
  - **Validation**: grep -n 'padding(.horizontal, 8)\|minimumScaleFactor\|truncationMode(.middle)' App/Chat/ChatComposerDock.swift App/Chat/ChatPicker.swift prints nothing
  - **Note**: Layout task. Task 5.2 and the screenshots prove it (no unit TC). If a fixture value still shows an ellipsis, follow R6; never narrow the inset.
<!-- opsx:tdd:5.1:end -->
- [x] 5.2 Add `.accessibilityElement(children: .contain)` and the identifier `chat-composer-card` to the composer card. In `UITests/ScreenshotTests.swift`, add one private helper and call it right before `coding-thread-live` and `epic-chat-live` are captured (D11).
<!-- opsx:tdd:5.2:begin -->
  - **Input**: the CI job ui-evidence (ScreenshotTests in the iOS Simulator, iPhone 16, both themes)
  - **Expected Output**: UI tests pass and 55 PNG files are written
  - **Validation**: ui-evidence green; 'Screenshots written: 55 of 55'
  - **Test Cases (behaviours to cover):**
    - TC1: running Coding Chat 'Review the release notes' (Stop shown) → `buttons["Model"].frame.minX − otherElements["chat-composer-card"].frame.minX` is 12 ± 1; `buttons["Effort"]` exists and is hittable; Model.maxX ≤ Effort.minX and Effort.maxX ≤ `buttons["Stop"]`.minX
    - TC2: running Epic Chat 'Core Seam Hardening & RSI v2' (Stop shown, grouped trigger `Claude · sonnet`) → the same three checks
<!-- opsx:tdd:5.2:end -->
- [x] 5.3 Keep the keyboard tests from `5fbc840` as they are: a transcript tap on its own, then a drag on its own, in Coding and Epic Chat, and Edit focusing the composer with no tap on it. Do not add a fallback from one gesture to the other. If the tap check fails on CI, fix the app (the transcript tap target), not the test (D2).
<!-- opsx:tdd:5.3:begin -->
  - **Input**: the CI job ui-evidence
  - **Expected Output**: The tap and drag checks pass on their own
  - **Validation**: covered by testNotionLightScreens, testCatppuccinFrappeScreensAndNordSwitch, testNotionLightEpicScreens, testCatppuccinFrappeEpicScreens (ScreenshotTests.swift:102-117, 197-211, 352-364 on 7b6a7df)
<!-- opsx:tdd:5.3:end -->

## 6. CI, review and render check

<!-- opsx:phase-summary:6:begin -->
**Goal**: Prove the final head of PR #23 and compare it with the board before anything is ticked.
**Input**: Phase 5 pushed to feat/harn-5185-composer-pickers-queue
**Output**: green macos and ui-evidence, a clean conductor-review, ## UI evidence in the PR body
**Validation**: gh pr checks 23 shows every check green on the head that is reported
<!-- opsx:phase-summary:6:end -->


- [x] 6.1 (was 4.3) Push, then read the `macos`, `ui-evidence` and `conductor-review` checks on that head. A check that stays queued gets re-run once (R7). Never call it green. Download `ios-simulator-screenshots` and open each of `coding-thread-live`, `epic-chat-live`, `coding-thread-queued`, `coding-queue-edited`, `coding-model-sheet`, `coding-effort-sheet`, `code-sheet-new` and `epic-model-sheet`, in both `notion-light` and `catppuccin-frappe`. Compare each with `docs/design/ios-chat-polish-preview.html`: the 12 pt card inset, both triggers with full values, Stop and Send in the running state, the queue tray, and the sheets with their cache notes. Fix mismatches. Rewrite the PR body's `## UI evidence` from these screenshots only, naming each screen and the kept differences: equal-width New Coding Chat triggers (D6), the 38 × 44 Stop and Send hit frames (D10), and the Worktree switch. Tick this task only after all of that.
<!-- opsx:tdd:6.1:begin -->
  - **Input**: gh pr checks 23; gh run download <run> -n ios-simulator-screenshots
  - **Expected Output**: macos, ui-evidence and conductor-review green on one head; each listed screen matches the board or has a kept difference written down
  - **Validation**: The PR body has a ## UI evidence section that names the head SHA, each screen in both themes and each kept difference
<!-- opsx:tdd:6.1:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-30 (re-plan: phases 5 and 6)
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 10 task(s)
- 11 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
