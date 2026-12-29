# Tasks: epic-chat-race-tests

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
| `conductor-ios` | `the prepared workspace` | `feat/epic-chat-race-tests` | Code changes — four unit tests in EpicChatCoreTests.swift |
<!-- opsx:repos-table:end -->


One file changes: `Packages/ConductorCore/Tests/ConductorCoreTests/EpicChatCoreTests.swift`.

The guards are already on `main`, so the new tests pass at once. Task 2.1 replaces rule 3 above: remove the
guard and see the test fail.

Test command, where the host has no Swift toolchain:

`docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter EpicChatCoreTests`

## 1. Race regression tests

<!-- opsx:phase-summary:1:begin -->
**Goal**: Check the four async orderings that no test covers
**Input**: EpicChatCore and ControlledTransport on main
**Output**: Four new tests in EpicChatCoreTests
**Validation**: EpicChatCoreTests passes
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Add a test for a draft typed while `startNewChat()` waits (D1). Hold the new-chat request in
      `ControlledTransport`, call `setComposerText`, then release it.
<!-- opsx:tdd:1.1:begin -->
  - **Input**: The test command above, with --filter EpicChatCoreTests
  - **Expected Output**: Test passes on the unchanged source
  - **Validation**: Fails with D3 edit 1
  - **Test Cases (behaviours to cover):**
    - TC1: startNewChat() with composer text "before", and setComposerText("typed while waiting") before the response arrives → session is the new one and composerText is "typed while waiting"
<!-- opsx:tdd:1.1:end -->
- [x] 1.2 Add a test for an active actions poll that returns after `openSession` finished (D1). Hold the poll,
      open the past session with its own cards, then release the poll.
<!-- opsx:tdd:1.2:begin -->
  - **Input**: The test command above, with --filter EpicChatCoreTests
  - **Expected Output**: Test passes on the unchanged source
  - **Validation**: Fails with D3 edit 2
  - **Test Cases (behaviours to cover):**
    - TC1: pollActions() held, openSession("past-1") completes with card "past", then the poll returns active card "live" with truncated true → actions are ["past"], actionsTruncated is false and pastSession is past-1
<!-- opsx:tdd:1.2:end -->
- [x] 1.3 Add a test for the chat read retry after a failed read (D2). Use `makeCore` with an ordered response
      list.
<!-- opsx:tdd:1.3:begin -->
  - **Input**: The test command above, with --filter EpicChatCoreTests
  - **Expected Output**: Test passes on the unchanged source
  - **Validation**: Fails with D3 edit 3
  - **Test Cases (behaviours to cover):**
    - TC1: baseline of 1 turn, then pollActions() returns 2 turns and the chat read fails with 500 → error is set and messages are unchanged; a second pollActions() with the same actions response → messages show the reply and error is nil
<!-- opsx:tdd:1.3:end -->
- [x] 1.4 Add a test for a delayed `load()` that returns after the follow read stored the reply. Use the
      request order in D4.
<!-- opsx:tdd:1.4:begin -->
  - **Input**: The test command above, with --filter EpicChatCoreTests
  - **Expected Output**: Test passes on the unchanged source
  - **Validation**: Fails with D3 edit 4
  - **Test Cases (behaviours to cover):**
    - TC1: load() held during a followed turn, the follow read stores the completed reply, then load() returns an older snapshot with turn_in_progress true → messages still show the reply, turnInProgress is false, liveTurn is nil and isLoading is false
<!-- opsx:tdd:1.4:end -->

## 2. Proof

<!-- opsx:phase-summary:2:begin -->
**Goal**: Show that each test detects the loss of its guard
**Input**: The four passing tests
**Output**: Four quoted failures and a source file with no diff
**Validation**: Full ConductorCore unit suite passes and only the test file changed
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Remove each guard in turn as D3 lists, and see the matching test fail. Restore the source after each
      one. Quote the four failures in the pull request.
<!-- opsx:tdd:2.1:begin -->
  - **Input**: The four temporary edits in D3, one at a time, each followed by the test command
  - **Expected Output**: Each edit makes its matching test fail. After the restore, the diff is empty
  - **Validation**: After the commit, git status is clean and git diff --exit-code origin/main...HEAD -- Packages/ConductorCore/Sources exits 0
<!-- opsx:tdd:2.1:end -->
- [x] 2.2 Run the full `ConductorCore` unit suite: the command above without `--filter`.
<!-- opsx:tdd:2.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
  - **Expected Output**: Exit code 0 with 0 failures
  - **Validation**: The macos CI job is green on the pull request
<!-- opsx:tdd:2.2:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 6 task(s)
- 4 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
