# Tasks: build-desk-conductor-chat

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
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — ConductorCore models, client, cores, tests and the App Desk/Conductor views |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the Desk and Conductor chat wire contract only |
| `chat-engine-py` | `read-only sibling checkout` | `main` | Not involved — confirms a dropped stream does not stop a turn |
<!-- opsx:repos-table:end -->


## 1. Core models and client

<!-- opsx:phase-summary:1:begin -->
**Goal**: Give the cores and views one typed, lenient view of the Desk and chat endpoints.
**Input**: main with HARN-4700 merged
**Output**: Models, sendUntilStream and the new client calls, tested
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Rebase onto `main` after HARN-4700 merged, and confirm its `ServerGate` view and shared `NoRedirectDelegate` exist (D13, R1)
- [x] 1.2 Add `Models/DeskModels.swift`: `DeskDecisionList`, `DeskDecision` (with `title`), `DeskBrief`, `DeskStep`, `DeskOption`, `DeskRecommendation`, `DeskMember`, `DeskDecisionChat`, all with lenient decoding (D3)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ModelDecodingTests
  - **Expected Output**: Exit 0; new decision decoding cases pass
  - **Validation**: Zero failed tests on Linux
  - **Test Cases (behaviours to cover):**
    - TC1: decode the `desk-decision-chat-running` fixture list (copied into the test) → one decision with title 'Restart hostd after the deploy', 2 options, 3 steps, project key 'HARN', chat turnInProgress true
    - TC2: decode `recommendation` as a bare string 'O1' and as {option_id: 'O1', why: 'x'} → both give optionId 'O1'; why nil and 'x'
    - TC3: decode a decision with only `id` plus an unknown field → succeeds with empty options, nil brief, title 'Decision'; cases for the title fallback: no brief but member question → question; only context → context
    - TC4: decode a brief missing `ask` → decision decodes with brief nil
    - TC5: decode `{decisions: 5}` → throws a decoding error (whole list fails, D3)
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add `Models/ConductorChatModels.swift`: `ConductorChatRef`, `ConductorSessionEntry`, `ConductorSessionView`, `ConductorMessage` (user, assistant, scope-line strip, tool count), `QueuedMessage`, `SendOutcome` (D3, D4)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ModelDecodingTests
  - **Expected Output**: Exit 0; chat model cases pass
  - **Validation**: Zero failed tests on Linux
  - **Test Cases (behaviours to cover):**
    - TC1: decode the `session.json` fixture → 2 messages: user text 'How long would the restart take on the host?', assistant text from its text part; turnInProgress true; status open
    - TC2: decode a user message whose text starts with 'Scope: HARN. Answer and order for this project only.\n\n' → text without that line; cases: operatorText present wins over text
    - TC3: decode an assistant message with two text parts and two tool parts → text joined with a blank line, toolCount 2; a message with role 'system' or no text and no tools → dropped
    - TC4: decode a `/conductor/chats` body with kinds main, project, decision and one unknown kind → 4 refs, unknown kind kept as its raw string
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Add `HTTPTransport.sendUntilStream(_:)` with a default that calls `send`, and the `URLSessionTransport` version on `bytes(for:)` with the Linux fallback (D4)
<!-- opsx:tdd:1.4:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter URLSessionTransportTests (macOS CI)
  - **Expected Output**: The stream case returns within 2 s; skipped on Linux
  - **Validation**: macOS job green
  - **Test Cases (behaviours to cover):**
    - TC1: URLSessionTransport.sendUntilStream against the loopback server answering 200 `application/x-ndjson` and never closing → returns status 200, empty body, within 2 s (skipped on Linux)
    - TC2: same call against a 202 JSON reply → returns 202 with the full JSON body
    - TC3: StubTransport (no override) sendUntilStream → returns the stubbed response (default extension)
<!-- opsx:tdd:1.4:end -->
- [x] 1.5 Extend `ConductorAPIClient`: `deskDecisions()`, `answerDecision(id:text:optionId:)`, `decisionChat(id:)`, `openDecisionChat(id:)`, `continueDecisionChat(id:)`, `conductorChats()`, `conductorSession(id:)`, `sendConductorMessage(sessionId:message:sendId:)`, `stopConductorTurn(sessionId:)`, `startMainConductorChat()`; share one JSON `post` helper with `createTerminal` (D4, Reuse)
<!-- opsx:tdd:1.5:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ConductorAPIClientTests
  - **Expected Output**: Exit 0; new client cases pass
  - **Validation**: Zero failed tests on Linux
  - **Test Cases (behaviours to cover):**
    - TC1: answerDecision(id: 'a/b', text: 'Approve', optionId: 'approve') with a stub 200 → request is POST /api/v1/conductor/desk/decisions/a%2Fb/answer with JSON {text, option_id} and X-Actor-Kind human; optionId nil → body has option_id null
    - TC2: answerDecision with a stub 409 {detail: {code: 'option_required', message: 'm'}} → throws .server(status: 409, code: 'option_required', message: 'm')
    - TC3: sendConductorMessage(sessionId:, message: 'hi', sendId: U) → POST /api/v1/conductor/sessions/{id}/messages with {message, send_id}; stub 200 with empty body → .started; stub 202 {queued_message, queued_messages:[1 item]} → .queued with 1 message; sendId nil → no send_id key
    - TC4: decisionChat(id:) with stub {session: null} → nil; openDecisionChat with stub 201 {session, started: true} → the session entry
    - TC5: request paths for deskDecisions, conductorChats, conductorSession, stopConductorTurn, continueDecisionChat, startMainConductorChat → GET /desk/decisions, GET /conductor/chats, GET /sessions/{id}, POST /sessions/{id}/stop, POST /desk/decisions/{id}/chat/continue, POST /all/sessions (one parametrised table)
    - TC6: createTerminal after the shared post helper → covered by the existing createTerminal tests in ConductorCoreTests
<!-- opsx:tdd:1.5:end -->

## 2. Core view-model cores

<!-- opsx:phase-summary:2:begin -->
**Goal**: Hold all Desk and chat behaviour in tested core classes.
**Input**: Phase 1
**Output**: DeskCore, ChatThreadCore, ConductorChatsCore
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `Desk/DeskCore.swift`: load, drafts, answer body, seeded-pick clearing, answer outcomes and the summary-refresh callback (D1, D2, D8, D9, D11)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter DeskCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests on Linux
  - **Test Cases (behaviours to cover):**
    - TC1: DeskCore.load() with a stub list of 2 decisions → state.decisions has 2 in server order, awaitingBrief from the body; a second load that fails → rows stay, state.error set
    - TC2: a decision with recommendation 'approve' among its options → draft.picked 'approve'; recommendation naming no option → picked nil
    - TC3: setWords('hold off') while picked is the seeded recommendation → picked nil; then setPicked('approve') then setWords('x') → picked stays 'approve'
    - TC4: answer body cases: words ' ' + picked 'approve' (label 'Approve') → text 'Approve', option_id 'approve'; words 'later' + picked nil → text 'later', option_id nil; both empty → no request sent and canSend false
    - TC5: answer() with stub 200 → decision removed from state and the summary-refresh callback fired once
    - TC6: answer() with stub 409 group_answered or 404 unknown_decision → decision removed, notice 'Already answered.'; with 409 option_required → decision kept, draft kept, error is the server message
    - TC7: a second answer() while the first is in flight (ControlledTransport) → only one request recorded
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add `Chat/ChatThreadCore.swift`: both sources, read, optimistic send, `send_id` reuse, queue, poll schedule through an injected clock, stop, continue, closed and answered states (D5, D6, D7, D11)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ChatThreadCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests on Linux; no real sleeps (injected clock)
  - **Test Cases (behaviours to cover):**
    - TC1: ChatThreadCore(.session(id)).load() with a session turn_in_progress true → messages shown, isPolling true; next tick read with turn_in_progress false and empty queue → isPolling false
    - TC2: send('hi') with stub .started → composer empty, one pending bubble; poll read with one more user message → pending bubble gone
    - TC3: send('hi') with stub 202 queued → no pending bubble, queued list from the reply, isPolling true
    - TC4: send('hi') with stub error → pending gone, composer text 'hi' (restored only when composer empty), error line set
    - TC5: .decision(id) with GET chat {session: null}, then send('why?') → requests: POST /desk/decisions/{id}/chat then POST /sessions/{new}/messages with a send_id; a failed send then retry of 'why?' → same send_id; a different text → new send_id
    - TC6: .decision(id) whose open-chat POST answers 409 decision_answered → error 'This decision is answered.', canSend false
    - TC7: .decision(id) with a closed session → isReadOnly true, canContinue true; continueChat() → POST .../chat/continue then reload shows status open
    - TC8: .session(id) with status closed → isReadOnly true, canContinue false; send attempted → no request
    - TC9: stop() with stub 409 no_turn_in_progress → no error; reload request recorded
    - TC10: a failed poll read → transcript kept, error set, polling continues on the next tick
<!-- opsx:tdd:2.2:end -->
- [x] 2.3 Add `Chat/ConductorChatsCore.swift`: load and new main chat with the open-main check (D10)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ConductorChatsCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests on Linux
  - **Test Cases (behaviours to cover):**
    - TC1: load() with 3 refs → state.chats in server order, needsCloseConfirm true when an open main ref exists, false otherwise
    - TC2: startNewMainChat() with stub 201 entry → returns the new session id and reloads the list
    - TC3: startNewMainChat() with stub 409 turn_in_progress → error 'Conductor is still answering. Try again when it finishes.', no id returned
<!-- opsx:tdd:2.3:end -->

## 3. App views

<!-- opsx:phase-summary:3:begin -->
**Goal**: Replace the Desk and Conductor placeholders with native views on the cores.
**Input**: Phase 2
**Output**: Desk and Conductor tabs working
**Validation**: macOS CI unsigned simulator build passes
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Add `App/Chat/`: `ChatThreadModel` (wraps the core, drives the 3 s timer and wake), `ChatThreadView` and `MessageText` (Markdown, safe links) (D5, D12, D16)
- [ ] 3.2 Add `App/Desk/`: `DeskModel`, `DeskListView` and `DecisionDetailView`, with the chat button opening `ChatThreadView` on a decision source (D14, D15)
- [ ] 3.3 Add `App/Conductor/`: `ConductorChatsModel` and `ConductorChatsView` with the New chat dialog (D17, D10)
- [ ] 3.4 In `RootTabView.swift`, put both tabs in `ServerGate` with models keyed by credentials, add the Desk badge, and remove `DeskPanel` and `ConductorPanel` (D2, D13, D14)

## 4. Verify

<!-- opsx:phase-summary:4:begin -->
**Goal**: Prove the change builds and matches the design.
**Input**: Phases 1–3
**Output**: Green CI and UI evidence in the PR
**Validation**: CI green; PR body has ## UI evidence
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 Run the Linux package tests and the macOS CI (`swift test`, `xcodegen generate`, unsigned simulator build); fix until green
<!-- opsx:tdd:4.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build ; then push and read the macos-15 CI job (swift test, xcodegen generate, xcodebuild build -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO)
  - **Expected Output**: Linux tests exit 0; CI job green
  - **Validation**: All CI checks pass on the PR head
<!-- opsx:tdd:4.1:end -->
- [ ] 4.2 Compare each new view with D14 to D17 by reading the code; write `## UI evidence` in the PR body saying no render was made (no render recipe, no simulator), list kept differences, and list the R5 checks for the first sideload

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-25
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 8 task(s)
- 38 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
