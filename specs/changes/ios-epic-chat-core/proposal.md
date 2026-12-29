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
