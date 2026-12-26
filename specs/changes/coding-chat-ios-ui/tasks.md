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
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — App/ screens, small ConductorCore additions, project.yml and README |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the merged coding-chat and repos routes, read only |
<!-- opsx:repos-table:end -->

## 1. Core support

<!-- opsx:phase-summary:1:begin -->
**Goal**: Give the screens tested rules and data before any view exists.
**Input**: main with HARN-4738 merged
**Output**: Core additions D2-D6 with unit tests
**Validation**: swift test --package-path Packages/ConductorCore
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 In `Chat/CodingChatsCore.swift`, store `unseenIDs`, make `unseenCount` computed, and
      replace `markSeen(id:)` with `markSeen(id:lastTurnAt:)`, which never moves a mark back.
      Update the existing tests to the new call (D2)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatsCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: load() where one idle chat has a newer lastTurnAt than its mark and one running chat too → unseenIDs holds only the idle chat's id (extend testFirstLoadMarksChatsAndLaterReplyCountsOnlyIdleChats)
    - TC2: markSeen(id:lastTurnAt:) with (a) a time newer than the listed lastTurnAt, then a load that returns that newer time, (b) a time older than the stored mark → (a) the chat stays seen after the load, (b) the stored mark is unchanged (extend testMarkSeenClearsUnseenAndPersistsForNewCore)
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `RepoRef` to `Models/TrackerModels.swift`, `ConductorAPIClient.repos()`, and
      `CodingChatsCore.loadRepos()` with `repos` sorted by name and `reposError` (D4)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ConductorCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: repos() on a stub body with two rows and one malformed row → GET /api/tracker/v1/repos is requested and the two valid repos are returned (extend the existing client route test)
    - TC2: loadRepos() on (a) an unsorted list, (b) a 500 → (a) repos sorted by name and reposError nil, (b) repos empty and reposError set, error unchanged
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Send the create request with a 60 s timeout. When create fails in transport, reload
      the list and keep the error (D4, R6)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatsCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: create(_:) where the POST fails in transport and the next list holds the new chat → nil is returned, the chat is listed and error is still set (extend testCreateReturnsAndListsChatAndCloseReloadsClosed)
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Add `Chat/CodingChatDraft.swift` with the workspace, mode, model, effort and label
      rules. Make `CodingChatThreadCore.defaultEffort` internal and use it (D3)
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatDraftTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: request for each workspace: repository with worktree on, repository with worktree off, new folder, folder with a path → repo_id+worktree true+build; repo_id+worktree false+plan; no repo_id, cwd or worktree; cwd only
    - TC2: request with (a) no repository chosen, (b) a blank folder path → nil
    - TC3: request with a blank label, a 100-character label, a blank model with an effort set → label nil; label of 80 characters; model and effort both nil
    - TC4: selectHarness after a model and effort were picked → both are empty. Choosing an existing folder → mode is plan. The effort rule itself is covered by testModelSelectionKeepsOrDefaultsEffort
<!-- opsx:tdd:1.4:end -->
- [x] 1.5 In `CodingChatThreadCore.applyView`, keep `pendingText` while the view has an active
      turn and the message is not stored (D5)
<!-- opsx:tdd:1.5:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: send returns 202, then wake() loads a view with an active turn and no stored row for the message → pendingText still shows it; the next view with no active turn and the stored row → pendingText is nil (extend testWakeDuringInFlightSendKeepsPendingText)
<!-- opsx:tdd:1.5:end -->
- [x] 1.6 Add `Chat/DictationText.swift` (D6)
<!-- opsx:tdd:1.6:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter DictationTextTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: updates over a base text: (a) growing partial results, (b) an ended segment and then a transcript that starts afresh, (c) an ended segment and then a transcript that begins with it, (d) an empty base → (a) base plus the last partial, (b) base, both segments, (c) base plus the longer transcript once, (d) no leading space
<!-- opsx:tdd:1.6:end -->

## 2. Shared primitives, tab and list

<!-- opsx:phase-summary:2:begin -->
**Goal**: Make Code the first tab, with a working list, badge and new-chat sheet.
**Input**: Phase 1
**Output**: Code tab, list and sheet; ChatThreadView on the shared primitives
**Validation**: CI simulator build succeeds
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `App/Chat/ChatPrimitives.swift` with `UserMessageBubble`, `ComposerTextField` and
      `ComposerSendButton`, moved from `ChatThreadView`. Use them there with the same look (D8)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; the moved views keep every font, colour, padding and disabled rule of the old code in the diff
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add `App/Coding/CodingChatsModel.swift` with the poller. Own it in `AppSession`, pass
      credentials and the capability, and publish `codingUnseenCount` (D1)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; with codingChats false the poller is never eligible, so no coding-chat request is made
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 In `App/RootTabView.swift`, add `AppTab`, the selection starting at `.code`, the first
      "Code" tab with its badge, and the `scenePhase` feed to the model. Add
      `App/Coding/CodingTabView.swift` with the four D9 states (D1, D9)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; tab order is Code, Terminals, Desk, Conductor, Runs and the start selection is .code
<!-- opsx:tdd:2.3:end -->
- [x] 2.4 Add `App/Coding/CodingChatsView.swift`: rows, unseen dot, closed section, swipe to
      close with the alert, empty state, new-chat button and thread navigation (D10)
<!-- opsx:tdd:2.4:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; every D10 row and state exists
<!-- opsx:tdd:2.4:end -->
- [x] 2.5 Add `App/Coding/NewCodingChatSheet.swift` on `CodingChatDraft`, with options and
      repositories loaded when it opens (D4, D11)
<!-- opsx:tdd:2.5:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; Start is disabled while draft.request is nil and a refused create stays in the sheet
<!-- opsx:tdd:2.5:end -->

## 3. Thread

<!-- opsx:phase-summary:3:begin -->
**Goal**: Run, read, steer and hand off a coding turn from the phone.
**Input**: Phases 1-2
**Output**: Thread screen with tool cards, controls, dictation and Terminal hand-off
**Validation**: CI simulator build succeeds
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `App/Coding/CodingChatThreadModel.swift` and `CodingChatThreadView.swift`:
      lifecycle, transcript, scroll-follow, working line, load failure, closed state, and
      `markSeen` whenever `chat.lastTurnAt` changes (D2, D12)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; every D12 state exists
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `App/Coding/CodingMessageRow.swift` (Markdown blocks, code box with copy, compact
      line) and `App/Coding/ToolCallCard.swift`. Test `isFinished` before `isError`. Keep
      expanded ids in the thread view (D12)
<!-- opsx:tdd:3.2:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; a running tool shows the spinner, not the failed mark
  - **Note**: A live, unfinished tool has isError true. Test isFinished first.
<!-- opsx:tdd:3.2:end -->
- [x] 3.3 Add the controls bar and the composer row, with Stop in place of send while a turn
      runs (D12)
<!-- opsx:tdd:3.3:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; Build cannot be picked when buildAllowed is false
<!-- opsx:tdd:3.3:end -->
- [x] 3.4 Add the "Open in Terminal" toolbar button and push `TerminalScreen` for the returned
      record (D7)
<!-- opsx:tdd:3.4:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; the button is off without a sessionId, while a turn runs, on a closed chat and during an open
<!-- opsx:tdd:3.4:end -->
- [x] 3.5 Add `App/Coding/SpeechDictation.swift` and the mic button. Add both usage strings to
      `project.yml`. Create the audio tap and Speech callbacks in `nonisolated static`
      functions (D6, R3)
<!-- opsx:tdd:3.5:begin -->
  - **Input**: CI macos job: xcodegen generate, then xcodebuild build -scheme ConductorMobile for the iOS Simulator
  - **Expected Output**: BUILD SUCCEEDED
  - **Validation**: The build succeeds; the generated Info.plist has both usage strings; no tap or Speech callback is written inside a @MainActor method
<!-- opsx:tdd:3.5:end -->

## 4. Documentation and verification

<!-- opsx:phase-summary:4:begin -->
**Goal**: Document the tab and prove the build and the look.
**Input**: Phases 1-3
**Output**: README, green CI and UI evidence
**Validation**: CI macos job green; PR body has ## UI evidence
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 Update `README.md`: five tabs, a "Code tab" section (list, new chat, Plan and Build,
      tool cards, dictation, Open in Terminal, badge), and the microphone and speech permissions
- [ ] 4.2 Push and read the `macos-15` CI job: `swift test`, the simulator build and the sideload
      build. Fix until green. Quote the results in the PR body (R1)
<!-- opsx:tdd:4.2:begin -->
  - **Input**: gh pr checks <pr> and gh run view <run> --log-failed
  - **Expected Output**: The macos job passes: swift test, simulator build, sideload build
  - **Validation**: Job conclusion is success at the PR head; results are quoted in the PR body
<!-- opsx:tdd:4.2:end -->
- [ ] 4.3 Compare every changed screen with D9 to D12 and the Visual Delta, state by state,
      `ChatThreadView` included. Fix each mismatch. Write `## UI evidence` in the PR body: the
      repo has no render recipe, the comparison table, any kept difference, and that the mic was
      not run on a device (R2, R3)
<!-- opsx:tdd:4.3:begin -->
  - **Input**: Each changed view read against design D9-D12 and the Visual Delta
  - **Expected Output**: A table: screen, state, match or kept difference with its reason
  - **Validation**: PR body has ## UI evidence with the table, the missing render recipe and the mic not run on a device
<!-- opsx:tdd:4.3:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-26
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 18 task(s)
- 11 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
