# Design: epic-chat-race-tests

Evidence is at `origin/main @ 53ee6bf`. `Core` is
`Packages/ConductorCore/Sources/ConductorCore/Chat/EpicChatCore.swift`. `Tests` is
`Packages/ConductorCore/Tests/ConductorCoreTests/EpicChatCoreTests.swift`.

## Context

HARN-5003 is merged (PR #17), so the code under test is on `main`. Each ordering has a guard:

| Case | Guard in Core |
|---|---|
| 1 Draft | `startNewChat` clears the composer only when it equals `composerAtStart` (`:418`) |
| 2 Late poll | `pollActions` checks the read generation and sequence (`:563`), then `pastSession` (`:566`) |
| 3 Retry | `restoreActionBaselineIfReadFailed` puts the old baseline back (`:734`) |
| 4 Late load | `load` checks `readGeneration` (`:219`), which `runFollow` advances before each read |

**Checked during planning.** A throwaway copy of the four tests ran in the `swift:6.1` container.
All 39 `EpicChatCoreTests` passed on the current source. Each new test failed when its guard was
removed (D3). The planned orderings are therefore reachable and the tests detect the regressions.

## Goals / Non-Goals

- Goal: each of the four orderings fails a test when its guard is lost.
- Non-goal: any change to `EpicChatCore.swift`. If a test fails on the unchanged source, check the test
  first, because the prototype passed.
- Non-goal: the follow loop's stop after three failed reads. PR #17 says this ticket tracks it, but the
  ticket goal does not name it. The hand-off reports the difference.

## Reuse

Searched `CheckedContinuation`, `ControlledTransport` and `StubTransport` in `Packages/`.

- `ControlledTransport` (`TestSupport.swift`): already holds each request open and answers it by index.
  Used as-is.
- `StubTransport` with `makeCore` (`Tests:300`): used as-is for case 3.
- `EpicTestFixtures`, `activateControlled` (`Tests:339`) and `waitUntil` (`Tests:286`): used as-is.
- `EpicStreamStubTransport` (`Tests:187`): left as-is. It cannot hold a chat read open.

Nearest existing tests, none of which covers a case:

- `testTC4StartNewChatSuccessAndConflict` never types during the request.
- `testLateActionPollForPreviousSessionIsDroppedAfterStartNewChat` covers a late poll after a new chat,
  not after a past session opens. `testPollAfterPastSessionOpensDoesNotMarkLoading` gets its poll
  response before the past session opens.
- `testTC2PollFailureKeepsActionsAndSetsActionsError` fails the actions read, not the chat read.
- `testTC7OldChatReadArrivingLateIsDropped` races two `load()` calls, with no follow read.

## Decisions

### D1 Reuse `ControlledTransport` (A1)

The ticket asks for a controllable stub transport. One exists in `TestSupport.swift`, and the race tests
in this class already use it. Rejected: a new stub type, which would duplicate it.

### D2 [planner-decided, H3] Case 3 uses `StubTransport`

Case 3 is a sequence of finished calls: poll, failed read, same poll, good read. No request overlaps
another, so the ordered response list states it fully and in fewer lines. Rejected: `ControlledTransport`,
which adds task and index handling and checks nothing more.

### D3 Prove each test by removing its guard

These tests pass on the current source, so "see it fail first" needs a temporary source edit. Make
one edit at a time in `EpicChatCore.swift`, run the class, then restore the file.

| Test | Temporary edit | Seen in planning |
|---|---|---|
| 1 | In `startNewChat`, replace the `composerAtStart` condition with `true` | Composer is empty |
| 2 | In `pollActions`, disable both guards after the actions read (`:563` and `:566`) | Cards are the active ones |
| 3 | In `restoreActionBaselineIfReadFailed`, always return early | No second chat read, error stays |
| 4 | In `load`, disable the first `readGeneration` guard, on the success path (`:219`) | Reply is lost and streaming restarts |

For test 2, disable both guards together: either one alone drops the late response.

### D4 Request order for case 4

After `activateControlled` (requests 0 to 4): send is 5, stream is 6, the delayed `load()` is 7, and the
follow read is 8. Start the `load()` while the stream is still held, then end the stream. This order
matters. A `load()` that starts after the follow read supersedes that read, which is another case
(`testSupersededFollowFailureAfterWakeDoesNotSetError`).

Give the core a `sleep` that only yields, and call `deactivate()` at the end, as the other follow tests do.

## Risks / Trade-offs

- **R1** [A wrong request index leaves a test waiting for ever] -> Assert the path of the held request before
  answering it, as the existing tests do.
- **R2** [A build host may have no Swift toolchain] -> Run the container command in `tasks.md`. The `macos` CI
  job also runs `swift test`.
- **R3** [A temporary edit from D3 gets committed] -> Task 2.1 checks that the source has no diff.

No integration test is needed: the behaviour is inside one class.

## Open Questions

None.
