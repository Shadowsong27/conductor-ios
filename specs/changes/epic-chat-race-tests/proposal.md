# Proposal: epic-chat-race-tests

## Why

The review of HARN-5003 (the epic chat core) found four async orderings that no test checks. The
code handles them today. A later edit could remove a guard and lose a draft, show wrong cards or
hide a reply, and CI would stay green.

## What Changes

- Add four unit tests to `EpicChatCoreTests`:
  1. A draft typed while the new-chat request is pending is kept.
  2. An active actions poll that returns after a past session opened leaves the past cards.
  3. A chat read that failed after a poll found a new turn is retried on the next identical poll.
  4. A delayed `load()` that returns after the follow read stored the reply changes nothing.
- No source change. No new stub type.

## Impact

- One file: `Packages/ConductorCore/Tests/ConductorCoreTests/EpicChatCoreTests.swift`.
- No app, API, dependency or CI change. No user-visible change.
