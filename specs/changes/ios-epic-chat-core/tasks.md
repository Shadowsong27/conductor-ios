# Tasks: ios-epic-chat-core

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
| `conductor-ios` | `the prepared workspace` | `feat/harn-5003-ios-epic-chat-core` | Code changes — ConductorCore models, client and cores, unit tests, board copy, AGENTS.md; re-plan fixes in EpicChatCore and EpicChatsListCore |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the wire shapes and the web text, read only |
<!-- opsx:repos-table:end -->


Re-plan (2026-12-29): phase 5 edits 4 files that PR #17 already holds:
`Chat/EpicChatCore.swift`, `Chat/EpicChatsListCore.swift`, `EpicChatCoreTests.swift` and
`EpicChatsListCoreTests.swift`. Phases 1 to 4 and task 6.1 are done on PR #17.

Files touched (25, tests included). Below `Packages/ConductorCore/Sources/ConductorCore/`: new
`Models/EpicChatModels.swift`, `Models/RoadmapModels.swift`,
`Networking/ConductorAPIClient+EpicChat.swift`, `Chat/EpicChatCore.swift`, `Chat/EpicChatText.swift`,
`Chat/EpicActionPlacement.swift`, `Chat/EpicBriefCore.swift`, `Chat/EpicChatsListCore.swift`; changed
`Models/ConductorChatModels.swift`, `Models/CodingChatModels.swift`, `Models/TrackerModels.swift`,
`Models/DaemonStateSummary.swift`, `Networking/ConductorAPIClient.swift`, `Desk/DeskCore.swift`,
`Runs/ProjectsCore.swift`. Tests: new `EpicChatCoreTests.swift`, `EpicChatTextTests.swift`,
`EpicBriefCoreTests.swift`, `EpicChatsListCoreTests.swift`; changed `ModelDecodingTests.swift`,
`ConductorAPIClientTests.swift`, `DeskCoreTests.swift`, `ProjectsCoreTests.swift`. Documents:
`docs/design/ios-epic-chat.html`, `AGENTS.md`.

No task changes a file under `App/` or `UITests/`. The screens are the follow-on ticket.

## 1. Models and client calls

<!-- opsx:phase-summary:1:begin -->
**Goal**: Decode every wire shape and add every client call the epic chat needs
**Input**: The server route table and D2, D3, D9, D10
**Output**: Models and client calls with tests
**Validation**: swift test on ModelDecodingTests and ConductorAPIClientTests
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add the epic chat models in `Models/EpicChatModels.swift` (D2, D6, D8): `EpicMode`,
      `EpicChatSnapshot`, `EpicChatSession`, `EpicAction`, `EpicActionList`, `EpicDecision`,
      `EpicPolicy`. Add the optional fields on `ConductorSessionEntry` and `CodingChatOptions`.
<!-- opsx:tdd:1.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'ModelDecodingTests'
  - **Expected Output**: All decoding tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: decode a chat body with a session (usage, one user and one assistant message with a tool part, one queued message) and turn_in_progress true -> the snapshot holds those values and the message times
    - TC2: decode a chat body with session null and agent_ready false -> session nil, no messages, agentReady false
    - TC3: decode an actions body with the four kinds, one unknown kind and one entry with no id -> four actions in the served order, truncated and the session turns kept
    - TC4: decode a decision with a null rationale, and a policy with missing keys -> empty rationale; policy reads required, manual, no brief and no guardrails
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add the roadmap and state models (D9, D10): `RoadmapEpic` and `EpicOverview` in
      `Models/RoadmapModels.swift`, `tracker` and `epicMode` on `TrackerItem`, and `AutopilotBlock` on
      `DaemonStateSummary`.
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'ModelDecodingTests'
  - **Expected Output**: All decoding tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: decode a roadmap epic whose features are running, in_progress, waiting_external, blocked, outcome done, outcome failed and outcome cancelled -> running 3, done 1, counted 6
    - TC2: decode daemon state with an autopilot block, with autopilot null, and with no autopilot key -> two epics and the gate mode; nil; nil
    - TC3: decode a tracker project and an epic with and without tracker and epic_mode -> the values, or nil
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add the client calls in `Networking/ConductorAPIClient+EpicChat.swift` for every route in the
      design table, and share the NDJSON reader (D3).
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'ConductorAPIClientTests'
  - **Expected Output**: All client tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: each new client method with an id that holds a slash -> the documented method, percent-encoded path, query and JSON body, with the human actor headers (table of cases)
    - TC2: sendEpicMessage answered 200, 202 and 422 -> started, queued with the full queue, and a server error with its code; a send with no pick has only message in its body
    - TC3: stopEpicTurn answered 409 no_turn_in_progress -> an empty queue and no error
    - TC4: epicTurnStream with text, tool and done lines -> the three events in order; answered 409 -> a server error with code no_turn_in_progress
    - TC5: covered by testCodingTurnStreamRefusesPathsOutsideCodingChats (the path guard stays)
<!-- opsx:tdd:1.3:end -->

## 2. Card words, placement and row text

<!-- opsx:phase-summary:2:begin -->
**Goal**: Give the screens finished text and card positions
**Input**: The models of phase 1; D6, D7, D9
**Output**: EpicChatText and EpicActionPlacement
**Validation**: swift test on EpicChatTextTests
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `Chat/EpicChatText.swift` with the card words, the row lines and the two draft texts
      (D6, D9). Take the time as a parameter.
<!-- opsx:tdd:2.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatTextTests'
  - **Expected Output**: All text tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: card words for an answer, a wave with 0, 2 and 5 filed keys, a decision, an operator next-wave decision, and a multi-line decision over 90 characters -> the web titles and summaries (table of cases)
    - TC2: a hand-off with each red line, each gate reason, a declined: reason, an unknown reason and settled true -> the web sentence, with It is settled. when settled (table of cases)
    - TC3: row lines for each case in the design D9 table, and one decision -> the exact text, with 1 decision in the singular
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add `Chat/EpicActionPlacement.swift` (D7).
<!-- opsx:tdd:2.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatTextTests'
  - **Expected Output**: All placement tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: two turns with an action before the first turn, one in each turn, and one exactly at the second turn's start -> header, first reply, and two under the second reply
    - TC2: an action in a turn with no stored reply, and an action with no time -> footer, and header
<!-- opsx:tdd:2.2:end -->

## 3. Epic chat state machine

<!-- opsx:phase-summary:3:begin -->
**Goal**: Run the epic chat without UIKit
**Input**: Phases 1 and 2; D4, D5
**Output**: EpicChatCore
**Validation**: swift test on EpicChatCoreTests
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `Chat/EpicChatCore.swift` with activate, send, queue, pick, follow and stop (D4 rules 1 to
      4, 6 and 9).
<!-- opsx:tdd:3.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All core tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: send with no session on a paused epic, then the stream ends -> the message is accepted, live text shows while it streams, and the stored reply replaces it
    - TC2: send while a turn runs, answered 202 -> the message is in queuedMessages and no pending bubble shows
    - TC3: send that fails with 503 -> the text is back in the composer and error is set
    - TC4: send before and after a model change -> the first body has no pick; the second has harness, model and effort
    - TC5: the stream answers 409 no_turn_in_progress -> the chat is read again and no error shows
    - TC6: stop with two queued messages and text in the composer -> the composer holds the queued texts, then the text; the queue is empty
    - TC7: an old chat read that answers after a newer one -> the newer messages stay
    - TC8: removeQueued on an open session -> the message leaves the queue; a 404 also removes it
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add the action poll, past sessions, new chat and compact to `EpicChatCore` (D4 rules 5, 7
      and 8).
<!-- opsx:tdd:3.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All core tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: a poll that reports a new session id, and one that reports turn_in_progress true with the same id -> the chat shows the new session; the running turn is followed
    - TC2: a poll that fails after a good one -> the old actions stay and actionsError is set
    - TC3: openSession on a closed session, then openActive -> read only with that session's messages and actions, canSend false; then the open chat again
    - TC4: startNewChat on an idle chat, and with 409 turn_in_progress -> an empty thread and a new session; the old thread stays and error is set
    - TC5: compact with no session, with a running turn, and idle with turns -> canCompact false, false and true; the idle one follows the compact turn
<!-- opsx:tdd:3.2:end -->
- [x] 3.3 Add the mode switch and the staged draft to `EpicChatCore` (D5). A staged text goes below any
      unsent text, once.
<!-- opsx:tdd:3.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All core tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: requestMode standard from autopilot, then a failed save -> the mode shows standard, then autopilot again with modeError set
    - TC2: requestMode standard from paused, then cancelMode, then again with confirmMode -> pendingMode is set and nothing is sent; after confirm the mode is standard
    - TC3: requestMode autopilot with no brief, and a save answered 409 north_star_brief_required -> needsBrief is true, the old mode stays and modeError is nil
    - TC4: stageDraft on an empty composer, on unsent text, and twice with one text -> the text; the text on a new line below; added once
<!-- opsx:tdd:3.3:end -->

## 4. Brief, decisions and epic lists

<!-- opsx:phase-summary:4:begin -->
**Goal**: Load the brief, the decisions and the epic rows
**Input**: Phase 1; D8 to D11
**Output**: EpicBriefCore, EpicChatsListCore, and the Desk and Projects reads
**Validation**: swift test on the four matching test classes
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `Chat/EpicBriefCore.swift` with the policy, the paged decisions, override and promote (D8).
<!-- opsx:tdd:4.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicBriefCoreTests'
  - **Expected Output**: All brief tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: load with a first page of 200 decisions and a second of 3 -> 203 rows, the newest numbered 203
    - TC2: override with a reason, with blank text, and answered 409 decision_promoted -> the row is overridden and the body has reopen true; no request; the message Retire its standing rule first.
    - TC3: promote answered 201, 422 text_required, then 201 with text -> promoted; promoteTextFor names the row; promoted. Text of 501 characters sends no request
    - TC4: the policy read fails and the decisions load -> the decisions show and policyError is set
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Add `Chat/EpicChatsListCore.swift` with the project and roadmap reads, the order, and the reply
      time read per row (D9).
<!-- opsx:tdd:4.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatsListCoreTests'
  - **Expected Output**: All list tests pass
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: two native projects and one plane project, epics in all three modes -> no roadmap request for the plane project; Autopilot, Standard, Paused order, then more running first
    - TC2: one of two roadmaps fails -> the other project's epics show and one error line is set
    - TC3: loadReplyTime for an autopilot, a paused and a failing epic -> the last turn time; no request; the row stays with no reply time and no error
<!-- opsx:tdd:4.2:end -->
- [x] 4.3 Add `DeskCore.loadAutopilot()` (D10) and `ProjectsCore.loadEpicOverviews(projectID:)` (D11).
<!-- opsx:tdd:4.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'DeskCoreTests|ProjectsCoreTests'
  - **Expected Output**: All Desk and Projects tests pass, existing ones unchanged
  - **Validation**: Zero failures. Each new assertion fails without this task. With no Swift toolchain on the build host, quote the macos CI job's test step.
  - **Test Cases (behaviours to cover):**
    - TC1: loadAutopilot with a block, with an empty list and with a failed read -> the block; nil; nil with no Desk error
    - TC2: loadEpicOverviews that succeeds and that fails -> counts by epic id; the epics stay and epicErrors is unchanged
    - TC3: a credential change while loadEpicOverviews is in flight -> the late answer is dropped
<!-- opsx:tdd:4.3:end -->

## 5. Late-response fixes (re-plan)

<!-- opsx:phase-summary:5:begin -->
**Goal**: Keep a past session read only when a send or compact answers late, and drop a stale reply time
**Input**: PR #17 head 592ee45; D13, D14
**Output**: Guarded send and compact, cleared repliedAt, three deterministic test cases
**Validation**: swift test on EpicChatCoreTests and EpicChatsListCoreTests (macos CI)
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 In `Chat/EpicChatCore.swift`, guard the `.started` branch of `send()` and the success path of
      `compact()`: when `state.pastSession != nil` after the await, start no follow and set no turn
      state (D13). Add one test each to `EpicChatCoreTests.swift`.
<!-- opsx:tdd:5.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All EpicChatCore tests pass, including the two new ones
  - **Validation**: Zero failures. Each new assertion fails without the fix. With no Swift toolchain on the build host, quote the macos CI job's test step on the final head.
  - **Note**: Hold the POST with ControlledTransport and answer the session and action reads first, so the order is fixed (R8).
  - **Note**: Do not touch the three-failed-reads retry test; HARN-5022 owns it.
  - **Test Cases (behaviours to cover):**
    - TC1: send() on the active chat; while its POST is held, openSession(id:) reads past-1 and its actions; then the POST answers 200 -> pastSession is still past-1, turnInProgress false, liveTurn nil, isSending false, and no GET .../autopilot-chat/stream request was made; after openActive() with a chat read that says turn_in_progress true, turnInProgress is true and the stream is requested
    - TC2: compact() on an idle chat with turns; while its POST is held, openSession(id:) reads past-1 and its actions; then the POST answers 200 -> pastSession is still past-1, turnInProgress false, liveTurn nil, isCompacting false, and no stream request was made
    - TC3: send() and compact() that answer 200 with no past session open -> covered by testTC1SendWithNoSessionStreamsLiveTextThenStoredReply and testTC5CompactGuardsAndFollowsTurn
<!-- opsx:tdd:5.1:end -->
- [x] 5.2 In `Chat/EpicChatsListCore.swift`, clear the row's `repliedAt` when `loadReplyTime(for:)` fails
      with an error other than cancellation (D14). Extend
      `testTC3LoadReplyTimeSkipsPausedAndIgnoresFailure`; add no new test function.
<!-- opsx:tdd:5.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatsListCoreTests'
  - **Expected Output**: All EpicChatsListCore tests pass
  - **Validation**: Zero failures. Each new assertion fails without the fix. With no Swift toolchain on the build host, quote the macos CI job's test step on the final head.
  - **Note**: Extend testTC3LoadReplyTimeSkipsPausedAndIgnoresFailure; add no new test function.
  - **Test Cases (behaviours to cover):**
    - TC1: loadReplyTime(for: e1) succeeds with last_turn_at 11:58, then a second loadReplyTime(for: e1) answers 500 -> e1.repliedAt is nil and state.error stays nil
<!-- opsx:tdd:5.2:end -->
- [x] 5.3 Fix four review findings: compare the first successful action poll with the loaded chat
      when there is no action baseline, treat a superseded follow failure as stale, apply only the
      latest reply read per epic, and page decisions by the raw server array length (D4, D8, D9).
<!-- opsx:tdd:5.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests|EpicChatsListCoreTests|EpicBriefCoreTests'
  - **Expected Output**: All epic chat, list and brief tests pass
  - **Validation**: Zero failures. Each new assertion fails without its fix. With no Swift toolchain on the build host, quote the macos CI job's test step on the final head.
  - **Test Cases (behaviours to cover):**
    - TC1: a failed first action poll followed by a running poll reloads the idle chat
    - TC2: a follow read held while wake() loads a newer idle snapshot and then failing with 500 leaves no error and keeps the newer snapshot
    - TC3: two overlapping reply reads for one epic keep the latest result, both on success and on failure
    - TC4: a 200-row decision page with one row lacking an id still advances to the next page and numbers every valid decision
<!-- opsx:tdd:5.3:end -->
- [x] 5.4 Fix three review findings on the 5.3 commit: read sessions again when the first action poll
      without a baseline reports a new session id, reset the follow failure streak when a newer read
      supersedes a failing read, and match concurrently issued test requests by URL path (D4.4, D4.5).
<!-- opsx:tdd:5.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All EpicChatCore tests pass
  - **Validation**: Zero failures. Each new assertion fails without its fix. With no Swift toolchain on the build host, quote the macos CI job's test step on the final head.
  - **Test Cases (behaviours to cover):**
    - TC1: a failed first action poll followed by a poll that reports a new session id reloads the sessions list and that session
    - TC2: after a superseded follow read fails, one fresh failed read leaves no error and the next read still runs; three fresh consecutive failures set the error
    - TC3: concurrent actions and stream requests are matched by URL path, so either arrival order passes
<!-- opsx:tdd:5.4:end -->
- [x] 5.5 Fix the sessions-read race: give `loadSessions()` a request sequence so a superseded
      response does not overwrite a newer list after `startNewChat` (D4.9).
<!-- opsx:tdd:5.5:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter 'EpicChatCoreTests'
  - **Expected Output**: All EpicChatCore tests pass
  - **Validation**: Zero failures. Each new assertion fails without the fix. With no Swift toolchain on the build host, quote the macos CI job's test step on the final head.
  - **Test Cases (behaviours to cover):**
    - TC1: after the first action poll fails, the next poll reports s2 and its sessions read is held while `startNewChat()` finishes for s3 -> the held older list does not overwrite the sessions
<!-- opsx:tdd:5.5:end -->

## 6. Board and checks

<!-- opsx:phase-summary:6:begin -->
**Goal**: Put the board in the repository and prove the final head in CI
**Input**: Phases 1 to 5; D12, D15
**Output**: Board copy, AGENTS.md line, green checks and a fresh review on the final head
**Validation**: The CI checks of task 6.2
<!-- opsx:phase-summary:6:end -->


- [x] 6.1 Copy the board unchanged from commit `175eb24e32f378dbd07bd0dfd40ed26c76f7e2f8` to
      `docs/design/ios-epic-chat.html`, and add it to the approved boards line in `AGENTS.md` (D12).
<!-- opsx:tdd:6.1:begin -->
  - **Input**: git diff --no-index --exit-code <(git show 175eb24e32f378dbd07bd0dfd40ed26c76f7e2f8:docs/design/ios-epic-chat.html) docs/design/ios-epic-chat.html; grep -c ios-epic-chat.html AGENTS.md
  - **Expected Output**: No diff, exit 0; grep prints 1 or more
  - **Validation**: The copied board is byte-identical and AGENTS.md names it
<!-- opsx:tdd:6.1:end -->
- [ ] 6.2 Push the fixes to PR #17 in one push and prove the final head (D15): `macos` (with its
      ConductorCore test step), `ui-evidence`, `public-repo-hygiene` and a fresh `conductor-review`
      all pass. Re-run a job that is cancelled with no runner using `gh run rerun <run-id> --failed`.
      Do not change `.github/`. State in the PR that part 1 changes no screen, and quote the macOS test
      summary line.
<!-- opsx:tdd:6.2:begin -->
  - **Input**: gh pr checks 17 --watch; gh api repos/Shadowsong27/conductor-ios/actions/runs/<run-id>/jobs; git diff --name-only origin/main...HEAD -- App UITests .github project.yml
  - **Expected Output**: macos, ui-evidence, public-repo-hygiene and conductor-review pass on the final head; the diff lists no file
  - **Validation**: All four checks green on one head, the macOS ConductorCore test summary line quoted in the PR, and no app, UI test, workflow or project file changed
  - **Note**: A job cancelled with an empty runner_name and 0 steps never ran: re-run it with gh run rerun <run-id> --failed (D15). Escalate as a runner capacity issue after two re-runs.
<!-- opsx:tdd:6.2:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 3 task(s)
- 4 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
