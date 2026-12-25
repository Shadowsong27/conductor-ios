# Tasks: build-terminal-session-inbox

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
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — core package and app |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the server behaviour only |
<!-- opsx:repos-table:end -->


## 1. Stream client in the core package

<!-- opsx:phase-summary:1:begin -->
**Goal**: Hold a true, live terminal stream across losses and sleep.
**Input**: Core package from the scaffold
**Output**: Tested stream client
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add `TerminalTarget` and `TerminalSocket.swift` (protocol, `refused(status:)` error, `URLSessionWebSocketTask` adapter), make `NoRedirectDelegate` internal, and add `terminalStreamRequest` to `ConductorAPIClient` (D2)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ConductorAPIClientTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: ask the API client for the stream request of a Conductor id, and of an external name with a space and a slash, observe on and off → a wss URL with the documented path, one encoded segment, cols, rows and observe 1 or 0, and the Bearer and both actor headers; the URL does not hold the token
    - TC2: on macOS, open the real socket on the loopback server that answers the upgrade with 302 → the refused error with status 302, and the server saw one request (skipped on Linux)
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `TerminalWebSocketClient` with its state, events, `TerminalClock`, held replay, input queue, 16 KiB chunks, pong answers and latency (D1, D3, D4)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter TerminalWebSocketClientTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: the fake socket delivers meta, two binary frames, ready and one more binary frame → phases connecting, hydrating, live; one hydrated event with the joined first two frames and the pane size; then one output event
    - TC2: send 40,000 bytes while live, then a second short text → the socket receives binary frames of 16,384, 16,384 and 7,232 bytes, then the short one, in order
    - TC3: send while connecting, hydrating and waiting → the call returns false and the socket receives no binary frame
    - TC4: the server sends ping → the socket receives pong; the client's own ping is answered after 40 ms of clock time → latency is 40 ms
    - TC5: the server sends an unknown frame type and unreadable text while live → the phase stays live and later output still arrives
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add retry, final reasons, `reconnectIfNeeded()` and `suspend()` to the client (D4, D5, D6)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter TerminalWebSocketClientTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: every attempt fails → the waits are 0.5, 1, 2, 4, 8, 15 and 15 s; an attempt that reaches ready and is then lost → the next wait is 0.5 s
    - TC2: call reconnectIfNeeded while waiting → a new socket opens with no wait, with the same observe value
    - TC3: call reconnectIfNeeded while live, once with a pong and once without → the first keeps the socket; the second opens a new one after 1.5 s of clock time
    - TC4: each final case of D5 (closed exited, closed detached, error unknown_terminal, upgrade refused 401 and 403) → the matching ended reason and no new socket; then reconnectIfNeeded → a new socket for detached only
    - TC5: closed idle, closed engine_lost, error chat_engine_offline, upgrade refused 502, 20 s without ready, and an own ping with no pong → waiting, with the server's reason for the error frame
    - TC6: suspend while waiting, then let the clock pass → no new socket until reconnectIfNeeded
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Add the Peek size, live mode changes and size updates to the client (D7, D8)
<!-- opsx:tdd:1.4:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter TerminalWebSocketClientTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: start in Peek with a 45x40 phone → the request asks for 1000x1000 with observe 1, and a phone size change sends no frame
    - TC2: switch from Peek to Fit while live → the socket receives mode observe false, then claim 45x40, and stays open; a later loss reconnects with observe 0 and 45x40
    - TC3: switch from Fit to Peek while live → the socket receives mode observe true, then a new socket opens with observe 1
    - TC4: in Fit, change the phone size while live, and reach ready with a different pane size → a resize frame, and a claim frame, each with the phone's size
<!-- opsx:tdd:1.4:end -->

## 2. Input and inbox logic in the core package

<!-- opsx:phase-summary:2:begin -->
**Goal**: Put key bytes and list rules where Linux can test them.
**Input**: Phase 1 types
**Output**: Input helpers and session list logic
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `TerminalInput` with the keybar bytes and the composer text rules (D10)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter TerminalInputTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: ask for the bytes of each keybar key, with application cursor keys on and off → the bytes in D10
    - TC2: compose a two-line text with an embedded paste-end sequence, with bracketed paste on and off → no escape character from the text remains, line breaks are carriage returns, and only the on case is wrapped; the submit return is a separate item
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Extend `InboxSession` with `attachedClients`, `target` and the first mode, and add `SessionInboxCore` with load, stop and create (D9, D11)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter SessionInboxCoreTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: load both lists, then reload with the external list failing → sorted rows of both kinds; after the failure all rows stay and one error text is set
    - TC2: read the first mode of sessions with 0 and 2 attached clients, of both kinds → Fit and Peek, and the target holds the id or the name
    - TC3: change the credentials while a load is running → the late answer is dropped and the list holds no old rows
    - TC4: stop a session with a good answer, a 404 and a 502 → the list reloads for the first two; the third sets an error and keeps the row
    - TC5: create with a 65-character label, a label with a bad character, and a relative folder → a validation text and no request; create with empty fields → a request with only the preset
<!-- opsx:tdd:2.2:end -->

## 3. Session Inbox screens

<!-- opsx:phase-summary:3:begin -->
**Goal**: Show which session waits, and start or stop one.
**Input**: Phase 2
**Output**: Terminals tab with list and New Session sheet
**Validation**: Simulator build is green in CI
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Split `ServerGatedContent` into `ServerGate` and `PlaceholderList`, and remove `TerminalsPanel`; Desk, Conductor and Runs look the same as before (D14)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: git diff origin/main -- App/RootTabView.swift
  - **Expected Output**: Unpaired state and the three other tabs keep their text, rows and refresh
  - **Validation**: Simulator build step is green in CI
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `SessionInboxModel` and `SessionInboxView` with every D15 state, the refresh rules in D14 and the stop dialog
- [x] 3.3 Add `NewSessionSheet`, and open the created session in Fit (D9, D15)

## 4. Terminal screen

<!-- opsx:phase-summary:4:begin -->
**Goal**: Read and answer a session on the phone.
**Input**: Phases 1 to 3
**Output**: Terminal screen, keybar and composer
**Validation**: Simulator build is green in CI
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `TerminalHostView`: the `TerminalView` subclass, its `UIViewRepresentable`, the Fit and Peek layouts, screen loading, links and font changes (D12, R1)
- [x] 4.2 Add `TerminalScreenModel`, which joins the client and the host view, passes `scenePhase` changes to `reconnectIfNeeded()` and `suspend()`, and closes the stream when the screen closes (D6, D8, D13)
- [x] 4.3 Add `TerminalScreen` with the mode switch, menu, status pill, bottom pill and pinch, and open it from the inbox (D13, D16)
- [x] 4.4 Add `TerminalKeybar` with the keys, haptics and the composer (D10, D16)

## 5. Verification

<!-- opsx:phase-summary:5:begin -->
**Goal**: Show that the change works and matches the design.
**Input**: Phases 1 to 4
**Output**: README, test results and UI evidence
**Validation**: All checks green
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 Update `README.md`: what the Terminals tab does, and what Peek and Fit mean for a desktop session (R1, R2)
- [ ] 5.2 Run the package tests on Linux, and get the macOS CI job green on the pull request (R3)
<!-- opsx:tdd:5.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build ; gh pr checks <pull request number>
  - **Expected Output**: All tests pass, and the macOS job is green
  - **Validation**: Quote the Linux summary line and the CI run link in the pull request
<!-- opsx:tdd:5.2:end -->
- [x] 5.3 Compare each view with D15 and D16 and fix differences; write `## UI evidence` in the pull request: no render was made and why, differences kept, and the R4 list for the operator's first sideload
<!-- opsx:tdd:5.3:begin -->
  - **Input**: Read each view beside the D15 and D16 tables
  - **Expected Output**: Each row of both tables has a matching part in the code
  - **Validation**: The pull request has a UI evidence section with the R4 list
<!-- opsx:tdd:5.3:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-25
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 9 task(s)
- 24 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
