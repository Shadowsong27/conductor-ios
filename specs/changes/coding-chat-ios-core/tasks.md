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
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — ConductorCore coding-chat models, client, stream reader, cores and tests |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the /api/v1/coding-chats wire contract (HARN-4735), read only |
| `chat-engine-py` | `read-only sibling checkout` | `main` | Not involved — source of the contract stream events and stored message parts, read only |
<!-- opsx:repos-table:end -->

## 1. Contract alignment and models

<!-- opsx:phase-summary:1:begin -->
**Goal**: Pin the merged HARN-4735 wire shape and decode it leniently.
**Input**: main with HARN-4735 merged
**Output**: CodingChatModels.swift and the codingChats capability, tested
**Validation**: swift test --package-path Packages/ConductorCore
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Rebase onto `main`. Confirm HARN-4735 is merged. In the read-only
      `agentic-conductor` checkout, read its `/api/v1/coding-chats` routes, the open-terminal
      answer, the options source and `capabilities.coding_chats`. List every path, field
      name and status code that differs from design D2 and D4 in the PR body. The merged code
      wins. Stop with `needs_input` if a route D4 needs is missing (D1, R1)
<!-- opsx:tdd:1.1:begin -->
  - **Input**: git -C <agentic-conductor checkout> grep -n 'coding-chats\|coding_chats' origin/main -- src
  - **Expected Output**: The merged HARN-4735 routes, bodies and the coding_chats capability are found; a list of differences from design D2/D4 is written
  - **Validation**: PR body has the alignment list; every route D4 needs exists, else the run stops with needs_input
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add `Packages/ConductorCore/Sources/ConductorCore/Models/CodingChatModels.swift`
      with the D2 types and lenient `init(from:)`. Derive the tool `inputSummary` from
      `card`, else `input`. Mark stored tool parts finished. Drop an unknown part type
      and a bad list row alone. Fixtures copy the merged HARN-4735 responses (D1, D2)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ModelDecodingTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: decode a CodingChatView fixture copied from the merged GET /api/v1/coding-chats/{id} answer → summary fields, user text (operatorText first), assistant parts in order (text, tool, compact), active turn and error are read
    - TC2: decode a chat view whose messages hold one malformed row, one part of an unknown type and an unknown status, harness and mode → the bad row and the unknown part are dropped; status and harness are unknown(value); mode is build
    - TC3: decode tool parts with (a) a card string map, (b) only input.command, (c) only input.file_path, (d) neither → inputSummary is the card text, the command, the path, and ""; each stored tool is finished
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add `codingChats` (`coding_chats`, default `false`) to `MobileCapabilities` in
      `Models/MobileSummary.swift` (D2)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ModelDecodingTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: decode a mobile summary with capabilities {coding_chats: true} and one with no coding_chats key → codingChats is true, then false
<!-- opsx:tdd:1.3:end -->

## 2. Transport and client

<!-- opsx:phase-summary:2:begin -->
**Goal**: Read NDJSON turn streams and call every coding-chat route.
**Input**: Phase 1 models
**Output**: HTTPTransport.lines and the D4 client methods, tested
**Validation**: swift test --package-path Packages/ConductorCore
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `HTTPLineStream` and `HTTPTransport.lines(_:)` in `Networking/HTTPTransport.swift`.
      The protocol default buffers through `send` and splits lines. `URLSessionTransport`
      uses `bytes(for:)` on a second session with a 300 s idle timeout, and cancels the bytes
      task when the consumer is cancelled (D3, R2, R4)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ConductorAPIClientTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests; the iOS simulator build compiles the bytes(for:) path
  - **Note**: The URLSession bytes path runs only on Apple platforms; its proof is the simulator build in CI (R4).
  - **Test Cases (behaviours to cover):**
    - TC1: lines(_:) on a stub transport whose body is "a\n\nb\n" → the stream yields "a" then "b" and finishes, with the stub's status code
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Add the D4 client methods in `Networking/ConductorAPIClient.swift`.
      `codingTurnStream(path:)` refuses a path outside `/api/v1/coding-chats/`.
      `stopCodingTurn` treats 409 `no_turn_in_progress` as success. `codingChatOptions`
      answers `nil` on 404 (D4)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter ConductorAPIClientTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: each D4 method against a stub answer → the request method, path (ids percent-encoded) and JSON body match the merged routes, and the answer decodes (list, create, get, start turn 202 → turnId and streamPath, open terminal → TerminalRecord, close)
    - TC2: codingTurnStream(path:) with a path outside /api/v1/coding-chats/ (another prefix, an absolute URL) → throws unexpectedResponse and sends no request
    - TC3: codingTurnStream(path:) on a stub NDJSON body of meta, text, tool, tool_result, done → yields the five decoded events in order
    - TC4: stopCodingTurn on 409 no_turn_in_progress → returns without error; on 500 → throws server error
    - TC5: codingChatOptions on 404 → nil; on 200 → the harness options
<!-- opsx:tdd:2.2:end -->

## 3. Turn stream and Markdown blocks

<!-- opsx:phase-summary:3:begin -->
**Goal**: Fold stream events into a live message and split replies for rendering.
**Input**: Phase 1 models
**Output**: CodingTurnStream.swift and MarkdownBlocks.swift, tested
**Validation**: swift test --package-path Packages/ConductorCore
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `Chat/CodingTurnStream.swift`: `CodingTurnEvent` line decoding and the `LiveTurn`
      fold, following the stored-row rules (D5)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingTurnStreamTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: fold text, text, tool(t1), tool_result(t1, isError false), text, done into LiveTurn → parts are text(merged), tool t1 finished not failed, text; isEnded true
    - TC2: fold tool(t1) with no result, then error{message} → t1 is unfinished, the error message is a separate text part, isEnded true
    - TC3: fold done{isError true, result "boom"} → a text part "boom" is added; done{isError false} adds no part
    - TC4: decode lines: invalid JSON, an unknown type, a valid queued → each is .other and none throws
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `Chat/MarkdownBlocks.swift`: split paragraphs and fenced code blocks; an unclosed
      fence runs to the end (D8)
<!-- opsx:tdd:3.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter MarkdownBlocksTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: split "intro\n```swift\nlet a = 1\n```\noutro" → paragraph(intro), code(language swift, "let a = 1"), paragraph(outro)
    - TC2: split text with a ~~~ fence and with a ``` fence that never closes → the ~~~ block is code; the unclosed fence is code to the end of the text
    - TC3: split "" and plain text with no fence → [] and one paragraph
<!-- opsx:tdd:3.2:end -->

## 4. Thread and list cores

<!-- opsx:phase-summary:4:begin -->
**Goal**: Give Part 2's views tested state machines for a chat and the chat list.
**Input**: Phases 1-3
**Output**: CodingChatThreadCore and CodingChatsCore, tested
**Validation**: swift test --package-path Packages/ConductorCore
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `Chat/CodingChatThreadCore.swift`: activate/wake load and re-follow, send with
      `turnOptions`, single follow task by generation, reload when the stream ends, retry
      after a stream error (injected `sleep`, at most 3 reloads in a row), 404 stream as
      ended, stop, close, `openTerminal`, and model/effort defaulting (D6, R3)
<!-- opsx:tdd:4.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatThreadCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: activate on a chat whose view has an active turn with a streamPath, stream lines text+done, then a reloaded view with the stored rows → state shows the live text while streaming, then messages equal the stored rows, liveTurn nil, sessionId set
    - TC2: send("fix it") with turnOptions (model, effort, plan) → the turn POST body carries message, model, effort and mode; pendingText shows until the reload; on 409 turn_in_progress the composer text is restored, the error is not shown, and the view is reloaded
    - TC3: a stream that throws mid-turn, then views that fail twice and succeed → after injected sleeps the core reloads and re-follows; three failed reloads in a row set the error and stop retrying
    - TC4: a stream request answering 404 → treated as ended: the view is reloaded and no error is shown
    - TC5: send on a closed chat, with blank text, or while a turn runs → no request is sent
    - TC6: change the model to one that (a) offers the current effort, (b) offers medium but not the current effort, (c) offers neither, (d) offers no efforts → effort stays, becomes medium, becomes the first effort, becomes ""
    - TC7: stop, close and openTerminal → stop and close reload the view (close makes it read-only); openTerminal sets openedTerminal to the returned record; a refusal sets the error
    - TC8: deactivate while following, then wake → the old follow ends without changing state and a fresh view load starts a new follow from an empty LiveTurn
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Add `Chat/CodingChatsCore.swift`: load, create, close, options, and seen marks in one
      `PreferenceStore` dictionary, pruned on load, with `unseenCount` (D7, R5)
<!-- opsx:tdd:4.2:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore --filter CodingChatsCoreTests
  - **Expected Output**: Exit 0
  - **Validation**: Zero failed tests
  - **Test Cases (behaviours to cover):**
    - TC1: first load of chats with lastTurnAt set → unseenCount 0 and each chat is marked; a later load where one idle chat has a newer lastTurnAt and one running chat has a newer lastTurnAt → unseenCount 1
    - TC2: markSeen(id:) on the unseen chat → unseenCount 0, and a new core on the same PreferenceStore reads it as seen
    - TC3: a load that no longer lists a chat → its seen entry is removed from the stored dictionary
    - TC4: create(_:) → the created summary is returned and listed; close(id:) → the chat shows closed after reload; a refusal sets the error
<!-- opsx:tdd:4.2:end -->

## 5. Verification

<!-- opsx:phase-summary:5:begin -->
**Goal**: Prove the package tests and the app build pass.
**Input**: Phases 1-4
**Output**: Green swift test and simulator build
**Validation**: CI macos job green
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 Run `swift test --package-path Packages/ConductorCore` and the CI simulator build
      (`xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme
      ConductorMobile -destination 'generic/platform=iOS Simulator'
      -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO`) on a macOS host or in PR CI.
      Quote the results in the PR body, with the task 1.1 alignment list
<!-- opsx:tdd:5.1:begin -->
  - **Input**: swift test --package-path Packages/ConductorCore; xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: Both exit 0 (locally on macOS or in the PR's macos-15 CI)
  - **Validation**: Zero failed tests, BUILD SUCCEEDED; results quoted in the PR body
<!-- opsx:tdd:5.1:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-26
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 10 task(s)
- 29 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
