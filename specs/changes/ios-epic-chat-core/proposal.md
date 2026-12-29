# Proposal: ios-epic-chat-core

## Why

The operator can steer an epic from Conductor Web's Autopilot chat, but not from the iPhone app. The
approved board `docs/design/ios-epic-chat.html` adds a native Epic Chat that works in Autopilot,
Standard and Paused mode. The server routes are live, so the app needs no backend change.

The full feature is about 3,500 lines. It ships as two ordered parts so that each pull request stays
reviewable.

## What Changes

**Part 1 (this change, HARN-5003): the data layer in `ConductorCore`, with unit tests.**

- Models and client calls for the epic chat, its sessions, actions, options, stream, stop, new,
  compact and queue; the epic mode; the policy; the decisions with override and promote; and the
  project roadmap counts.
- `EpicChatCore`: the thread state machine (send, queue, follow, stop, compact, new, past session,
  mode switch, action poll).
- `EpicBriefCore`: the Brief & Log state (policy, decisions, override, promote).
- `EpicChatsListCore`: every open epic across projects, for the Conductor tab.
- The Autopilot block on the daemon state, and epic counts for the Desk strip and the project rows.
- Card words, card placement and row text as pure functions.
- The approved board copied into `docs/design/`, and named in `AGENTS.md`.

**Part 2 (declared follow-on ticket): the SwiftUI screens.** `EpicChatView`, the three entry points,
the mode strip, action cards, the Brief & Log and Sessions sheets, fixtures, and the light and dark
Simulator screenshots. `design.md` holds the design of both parts.

No screen changes in part 1. No backend change in either part.

## Impact

- Code: `Packages/ConductorCore` only, plus two documentation files.
- API: reads and writes existing Conductor routes. No new route.
- Dependencies: none added.
- Existing callers: new fields on shared models are optional or have defaults.

## Re-plan (2026-12-29)

PR #17 (`feat/harn-5003-ios-epic-chat-core`, head `592ee45`) holds part 1. The builder used all five
coder rounds. The epic owner answered the escalation with Replan (gate `625af8df`): reuse PR #17 and
plan only the remaining core fixes.

- `EpicChatCore.send` and `compact` must not start the live stream when their 200 arrives after a past
  session opened (D4 rule 7). See D13.
- `EpicChatsListCore.loadReplyTime` must clear `repliedAt` when the sessions read fails (D9). See D14.
- Each of the three cases gets a deterministic unit test.
- The cancelled `macos` and `ui-evidence` jobs are diagnosed in D15. The final head needs passing
  `macos` core tests, `ui-evidence` and a fresh review before the daemon merges.

Out of scope: the three-failed-reads retry test in the follow loop stays with HARN-5022. The re-plan
touches 4 files, all already in PR #17.
