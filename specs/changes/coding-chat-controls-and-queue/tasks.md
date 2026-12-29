# Tasks: coding-chat-controls-and-queue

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
| `conductor-ios` | `the prepared workspace` | `feat/harn-4957-coding-chat-controls-and-queue` | Code changes — ConductorCore models, client, thread core; app sheets and composer; fixtures, UI tests, CI list, AGENTS.md |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — the options, usage, compact and queue routes are already merged (HARN-4909) |
| `chat-engine-py` | `read-only sibling checkout` | `main` | Not involved — source of the queue route and QueuedMessage wire shape, read only |
<!-- opsx:repos-table:end -->


Files touched (21, tests included): ConductorCore `Models/CodingChatModels.swift`,
`Networking/ConductorAPIClient.swift`, `Chat/CodingChatThreadCore.swift`, `Chat/CodingChatsCore.swift`,
new `Chat/CodingUsageText.swift`; tests `ModelDecodingTests.swift`, `ConductorAPIClientTests.swift`,
`CodingChatThreadCoreTests.swift`, `CodingChatsCoreTests.swift`; app `App/Coding/CodingChatThreadView.swift`,
`CodingChatThreadModel.swift`, `CodingChatsModel.swift`, `NewCodingChatSheet.swift`, new
`ModelEffortSheet.swift`, `CodingContextSheet.swift`, `QueuedMessageCard.swift`; `App/UIFixtures.swift`,
`UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`, plus `README.md` only if it lists
the screenshot count.

## 1. ConductorCore: wire models and client calls

<!-- opsx:phase-summary:1:begin -->
**Goal**: Decode usage and queued messages and add the options, compact and queue client calls (D1, D4, D7).
**Input**: origin/main ConductorCore; merged HARN-4909 server wire shapes (design Context).
**Output**: CodingChatUsage, CodingQueuedMessage, CodingTurnSendResult, CodingUsageText and the new client calls, with tests.
**Validation**: swift test --package-path Packages/ConductorCore exits 0
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 In `Models/CodingChatModels.swift` add `CodingChatUsage` (with `contextFraction`, `contextPercent`,
      `cacheHitPercent`) and `CodingChatSummary.usage`, per design D4; add `CodingQueuedMessage`,
      `CodingChatView.queuedMessages` and `CodingTurnSendResult`, per design D7. All decoding is lenient: a
      missing or malformed `usage` is nil, a queued entry without `id` or `text` is dropped.
      Validation: `swift test --package-path Packages/ConductorCore --filter ModelDecodingTests`.
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ModelDecodingTests
  - **Expected Output**: All ModelDecodingTests pass, including the extended coding chat view cases
  - **Validation**: Zero failures; the new usage and queued_messages assertions fail on origin/main
  - **Test Cases (behaviours to cover):**
    - TC1: decode the merged-server coding chat view fixture with usage {input_tokens 2200, output_tokens 500, cache_read_tokens 9000, cache_write_tokens 340, cost_usd 0.34, context_tokens 84000, context_window 200000} and queued_messages [{id q1, text 'Also…', created_at, updated_at}] → summary.usage has those values, contextPercent 42, cacheHitPercent 78; view.queuedMessages == [q1] (extend testDecodesCodingChatViewFromMergedServerFixture)
    - TC2: usage null, usage missing, usage a string, and usage with context_window 0 or null → usage nil for the first three; contextFraction/contextPercent nil for the last while token totals decode; missing token counts read as 0; the chat still decodes (extend testDropsMalformedCodingRowsAndUnknownPartsAndDecodesUnknownEnums)
    - TC3: queued_messages with an entry missing id and an entry missing text, and queued_messages missing → those entries dropped, missing list reads []
    - TC4: CodingTurnSendResult from {state:'queued', queued_message, queued_messages:[2], turn_id, stream} → .queued with 2 messages; from {turn_id, chat_id, state:'running', stream} → .started with that stream path
    - TC5: cacheHitPercent with input+cacheRead+cacheWrite == 0 → nil; context_tokens greater than context_window → contextFraction 1.0
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `Chat/CodingUsageText.swift` with `tokens(_:)`, `contextLine(_:)` and `detailLine(_:turns:)`,
      per design D4.
      Validation: `swift test --package-path Packages/ConductorCore --filter ModelDecodingTests`.
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ModelDecodingTests
  - **Expected Output**: CodingUsageText cases pass
  - **Validation**: Zero failures
  - **Note**: Put these cases in one test function in ModelDecodingTests (or one small CodingUsageTextTests file) — one new function, a table of cases.
  - **Test Cases (behaviours to cover):**
    - TC1: CodingUsageText.tokens for [0, 950, 8400, 84000, 200000, 1000000, 1200000] → ['0','950','8.4k','84k','200k','1M','1.2M']
    - TC2: contextLine(usage with 84000/200000) → '42% · 84k / 200k'; usage with no context window → nil
    - TC3: detailLine(usage with cache hit 78% and cost 0.34, turns 12) → 'Cache hit 78% · 12 turns · $0.34'; usage nil and turns 1 → '1 turn'; cost nil → no cost part
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 In `Networking/ConductorAPIClient.swift`: add `codingOptions()` (`GET /api/v1/coding-chats/options`)
      and remove `codingChatOptions(chatId:)` (D1); make `startCodingTurn` return `CodingTurnSendResult`; make
      `stopCodingTurn` return the taken `[CodingQueuedMessage]`; add `compactCodingChat(chatId:)`,
      `codingChatQueue(chatId:)` and `removeQueuedCodingMessage(chatId:messageId:)` with a private
      `performNoContent` that accepts a 2xx with an empty body (D6, D7). No force-unwraps (`AGENTS.md`).
      Validation: `swift test --package-path Packages/ConductorCore --filter ConductorAPIClientTests`.
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ConductorAPIClientTests
  - **Expected Output**: All ConductorAPIClientTests pass
  - **Validation**: Zero failures; requests carry the expected method and path
  - **Test Cases (behaviours to cover):**
    - TC1: codingOptions() against a 200 options body → GET /api/v1/coding-chats/options and the decoded CodingChatOptions (replace testCodingChatOptionsReturnsNilOn404AndOptionsOn200)
    - TC2: compactCodingChat(chatId:'chat 1') → POST /api/v1/coding-chats/chat%201/compact with no body, returns the started turn's stream path; a 409 turn_in_progress → throws ConductorAPIError.server(409,'turn_in_progress',_)
    - TC3: removeQueuedCodingMessage against 204 with empty body → returns without error, request is DELETE .../queue/q1; against 404 queued_message_not_found → throws server(404,…); codingChatQueue → GET .../queue decodes the list
    - TC4: stopCodingTurn against {stopped:true, queued_messages:[q1,q2]} → returns [q1,q2]; against 409 no_turn_in_progress → returns [] (extend testStopCodingTurnTreatsNoTurnInProgressAsSuccess)
    - TC5: startCodingTurn against a queued 202 body → .queued; against a started 202 body → .started (extend testCodingChatClientMethodsSendMergedRoutesAndDecodeAnswers)
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 `CodingChatsCore.loadOptions(forceRefresh:)` drops `chatId` and calls `codingOptions()`, keeping its
      retry rules (D1). Update `CodingChatsCoreTests` (`testLoadOptionsRetriesAfterFailureAndMissingChat`,
      `testLoadOptionsForceRefreshReplacesOptionsAndKeepsPreviousOnFailure`) to the new route.
      Validation: `swift test --package-path Packages/ConductorCore --filter CodingChatsCoreTests`.
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatsCoreTests
  - **Expected Output**: All CodingChatsCoreTests pass
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: loadOptions() with a 200 from /api/v1/coding-chats/options → state.options set with no chat listed; a failure then a second call → retried and set; forceRefresh replaces options and a failed refresh keeps the previous (update the two existing loadOptions tests to this route)
<!-- opsx:tdd:1.4:end -->

## 2. ConductorCore: compact and the queue lifecycle

<!-- opsx:phase-summary:2:begin -->
**Goal**: Let the thread core queue sends during a turn, remove queued messages, return them on stop, and run a compact turn (D6, D8).
**Input**: Phase 1 models and client calls.
**Output**: CodingChatThreadCore with queuedMessages, removeQueued, compact and the new canSend rule; updated tests.
**Validation**: swift test --package-path Packages/ConductorCore exits 0
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 In `Chat/CodingChatThreadCore.swift` add `State.queuedMessages`, `State.removingQueuedIds`,
      `State.isCompacting`, `State.canCompact`; set `queuedMessages` in `applyView`; change `canSend` to
      `chat open && !isSending && !(liveTurn?.isEnded ?? false)` (D8).
- [x] 2.2 Change `send` for a queuing send (no pending bubble, `mode: nil`, `.queued` answer sets the queue and
      leaves the follow alone; a `.started` answer takes today's path), per design D8.
<!-- opsx:tdd:2.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: Queue send cases pass
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: activate on a chat with a running turn, setComposerText('next'), send() with the server answering a queued body → POST /turns body has message 'next' and no mode key; state.queuedMessages equals the answer's list; composerText ''; pendingText nil; liveTurn still the followed turn
    - TC2: same running chat, server answers a started body → state follows the new stream (today's started path)
    - TC3: idle chat send → body still carries mode and pendingText shows until reload: covered by testSendPostsTurnOptionsShowsPendingUntilReloadAndHandlesConflict
    - TC4: ended live turn waiting for its reload → send ignored: covered by testSendWaitsForReloadOfEndedTurn
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 Add `removeQueued(id:)` (DELETE; 404 re-reads `GET .../queue` with no error) and change `stop()` to
      merge the taken texts into the composer (queued texts, then the current text, empties dropped, joined
      with "\n") and clear `queuedMessages`, per design D8.
<!-- opsx:tdd:2.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: Queue remove and stop cases pass
  - **Validation**: Zero failures
  - **Test Cases (behaviours to cover):**
    - TC1: view with queuedMessages [q1,q2], removeQueued(id:'q1') with DELETE 204 → queuedMessages [q2], removingQueuedIds empty, error nil
    - TC2: removeQueued(id:'q1') with DELETE 404 and GET /queue answering [] → queuedMessages [], error nil; with DELETE 500 → queuedMessages unchanged, error set
    - TC3: composerText 'draft', stop() answering queued_messages [q1 'a', q2 'b'] → composerText 'a\nb\ndraft', queuedMessages []; composerText '' → 'a\nb'
    - TC4: a reload after the turn ends with an empty queue and a new active_turn → queuedMessages [] and the flush turn is followed
<!-- opsx:tdd:2.3:end -->
- [x] 2.4 Add `compact()`: success follows the compact turn like a started send; 409 `turn_in_progress` reloads
      with no error; other errors set `state.error` (D6). Update
      `testSendIsIgnoredForClosedBlankOrRunningChat` and `testWakeReloadFailureKeepsRunningTurnAndBlocksSend` to
      the new `canSend` rule (R3); `testSendWaitsForReloadOfEndedTurn` stays unchanged and passing.
      Validation: `swift test --package-path Packages/ConductorCore`.
<!-- opsx:tdd:2.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore
  - **Expected Output**: Whole ConductorCore suite passes
  - **Validation**: Zero failures; the two updated tests assert the new canSend rule
  - **Test Cases (behaviours to cover):**
    - TC1: idle chat with a session_id, compact() with a started 202 → POST /compact, liveTurn non-nil, turnStartedAt == injected now, the compact stream is followed, isCompacting false afterwards
    - TC2: compact() answered 409 turn_in_progress → error nil and the chat view is reloaded; answered 500 → error set
    - TC3: canCompact false for a closed chat, a chat with session_id nil, and a chat with a running turn
    - TC4: running chat → canSend true; closed chat or blank text → send ignored (update testSendIsIgnoredForClosedBlankOrRunningChat and testWakeReloadFailureKeepsRunningTurnAndBlocksSend)
<!-- opsx:tdd:2.4:end -->

## 3. App: Model & Effort pill and sheet

<!-- opsx:phase-summary:3:begin -->
**Goal**: Replace the model/effort menus and pickers with one shared bottom sheet (D2, D3).
**Input**: Phase 1 options call; existing selectModel/selectEffort in core and draft.
**Output**: ModelEffortSheet used by the thread pill and the New Coding Chat row.
**Validation**: CI macos job: unsigned Simulator build succeeds
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Add `App/Coding/ModelEffortSheet.swift` per design D2 (model cards, effort segmented control,
      `Theme.popover` sheet, "Done"). Theme tokens only.
- [ ] 3.2 In `CodingChatThreadView.controlsBar` replace `modelMenu` and `effortMenu` with the model pill (D3)
      that presents `ModelEffortSheet` bound to `model.selectModel` / `model.selectEffort`. Delete the two menus
      and `menuLabel`.
- [ ] 3.3 In `NewCodingChatSheet`, replace the two pickers in the model section with the model row that presents
      `ModelEffortSheet` bound to the draft (D2); `loadInitialData` calls `model.loadOptions(forceRefresh: true)`
      whether or not a chat is listed (D1); `CodingChatsModel.loadOptions` follows the new signature. Move
      `harnessTitle` into a shared `CodingHarness.displayName` app extension (in `ModelEffortSheet.swift`'s file
      or the sheet file) used by both sheets.
      Validation: `xcodegen generate && xcodebuild build -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO` (CI `macos` job).
<!-- opsx:tdd:3.3:begin -->
  - **Input**: xcodegen generate && xcodebuild build -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: BUILD SUCCEEDED (CI macos job)
  - **Validation**: CI macos job green; no test cases: view code is proven by the build and task 5.2's screenshots
<!-- opsx:tdd:3.3:end -->

## 4. App: context ring, Context sheet, queue while streaming

<!-- opsx:phase-summary:4:begin -->
**Goal**: Show context usage, offer compact, and keep the composer active with queued cards (D5, D9).
**Input**: Phase 2 core state.
**Output**: Ring pill, CodingContextSheet, QueuedMessageCard and the streaming composer.
**Validation**: CI macos job: unsigned Simulator build succeeds
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 Add the context ring pill toolbar item before the terminal button, shown only with a context percent
      (D5).
- [ ] 4.2 Add `App/Coding/CodingContextSheet.swift` per design D5 (window card, detail line, field rows, "Compact
      context"); add `compact()` to `CodingChatThreadModel` and the thread model's forwards for
      `removeQueued(id:)`.
- [ ] 4.3 Change `composerRow` per design D9: placeholder "Queue a follow-up…" while a turn runs, identifier
      `coding-composer`, Stop and send side by side while running.
- [ ] 4.4 Add `App/Coding/QueuedMessageCard.swift` and render one card per queued message after the status row;
      add `queuedCount` to `CodingScrollTrigger` (D9).
      Validation: the CI `macos` job's unsigned Simulator build passes.
<!-- opsx:tdd:4.4:begin -->
  - **Input**: xcodegen generate && xcodebuild build -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: BUILD SUCCEEDED (CI macos job)
  - **Validation**: CI macos job green
<!-- opsx:tdd:4.4:end -->

## 5. Fixtures, screenshots, CI and docs

<!-- opsx:phase-summary:5:begin -->
**Goal**: Capture the new screens in both themes (D10).
**Input**: Phases 3-4 views.
**Output**: Fixture data, three new screens per theme, CI list and AGENTS.md count raised by 6.
**Validation**: CI screenshot step reports zero missing PNGs
<!-- opsx:phase-summary:5:end -->


- [ ] 5.1 Extend `App/UIFixtures.swift` per design D10: chat-1 `options`, `usage`, `branch`, `isolated`,
      `session_id`; the `/api/v1/coding-chats/options` route; the chat-2 `/turns` queued answer.
- [ ] 5.2 Extend `ScreenshotTests.captureScreens` per design D10 with `coding-model-sheet`,
      `coding-context-sheet` and `coding-thread-queued`, and find the composer by the `coding-composer`
      identifier.
<!-- opsx:tdd:5.2:begin -->
  - **Input**: CI screenshot step: xcodebuild test -scheme ConductorMobile -only-testing:ConductorMobileUITests (run by CI on macos-15)
  - **Expected Output**: notion-light-* and catppuccin-frappe-* coding-model-sheet, coding-context-sheet and coding-thread-queued PNGs exist and are non-empty
  - **Validation**: The CI screenshot step reports zero missing screenshots and the UI tests pass
<!-- opsx:tdd:5.2:end -->
- [ ] 5.3 Add the three screens to the per-theme list in `.github/workflows/ci.yml` (whichever job holds the
      screenshot step) and raise the "of N" total by 6; raise `AGENTS.md`'s "N named PNG files" by 6 (D10). After a
      rebase, recount on the new `main` and keep both changes' screens (D12).
      Validation: `grep -n 'coding-thread-queued' .github/workflows/ci.yml` shows the screen in the list, and the
      "of N" number equals the count in `AGENTS.md`.
<!-- opsx:tdd:5.3:begin -->
  - **Input**: grep -n -E 'coding-thread-queued|of [0-9]+' .github/workflows/ci.yml; grep -n 'named PNG' AGENTS.md
  - **Expected Output**: the screen list contains coding-model-sheet, coding-context-sheet and coding-thread-queued; the 'of N' number equals the AGENTS.md count
  - **Validation**: Both numbers match and equal the base count + 6
<!-- opsx:tdd:5.3:end -->

## 6. Render check

<!-- opsx:phase-summary:6:begin -->
**Goal**: Compare the rendered screens with the approved board and record kept differences.
**Input**: The PR's ios-simulator-screenshots artifact.
**Output**: ## UI evidence section in the PR body.
**Validation**: PR body has ## UI evidence covering each listed screen
<!-- opsx:phase-summary:6:end -->


- [ ] 6.1 Open the PR's `ios-simulator-screenshots` artifact. Compare `coding-model-sheet`,
      `coding-context-sheet`, `coding-thread-queued` and `coding-thread` (composer bar) in both themes against
      board regions: Model & Effort sheet (lines 883-913), Context sheet (915-939), ring pill (1055-1061),
      queued cards (664-671), composer (831-848), New Coding Chat model row (960-964). Fix mismatches, then
      write `## UI evidence` in the PR body with the kept differences from the design's Visual Delta.
      Validation: every listed PNG is present in the artifact and the PR body has a `## UI evidence` section.
<!-- opsx:tdd:6.1:begin -->
  - **Input**: Download the PR's ios-simulator-screenshots artifact (gh run download) and open the listed PNGs
  - **Expected Output**: Each screen matches its board region, apart from the kept differences listed in design.md Visual Delta
  - **Validation**: PR body has a ## UI evidence section naming each compared screen and each kept difference
<!-- opsx:tdd:6.1:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 12 task(s)
- 26 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
