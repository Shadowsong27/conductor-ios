## Why

HARN-4739 is Part 2 of Native Coding Chat on iOS (HARN-4738, epic HARN-4731). Part 1 merged
the `ConductorCore` models, client, turn stream and state machines. The server routes
(HARN-4735) are merged too. The app has no screen for them yet, so the operator still needs a
raw terminal to run a coding turn from the phone.

## What Changes

- A new first tab, **Code**, selected at launch. Terminals, Desk, Conductor and Runs keep
  their order after it.
- A chat list with status, last preview, an unseen dot, swipe to close, and a tab badge.
- A new-chat sheet: harness, workspace (repository, new folder or existing folder), worktree,
  Plan or Build, model and effort.
- A thread screen: streamed replies with code blocks, collapsible tool cards, per-turn model,
  effort and Plan or Build, Stop, dictation and **Open in Terminal**.
- A clear state for a server without Coding Chat, with an **Open Terminals** button.
- Small `ConductorCore` additions the screens need: which chats are unseen, a seen mark from
  the open thread, the repository list, the new-chat rules and dictation text merging.
- One core fix: the operator's message stays visible when the app wakes during a turn.
- Three shared chat primitives, taken out of `ChatThreadView` with no visual change.

**Repair (re-plan of 2026-12-26).** The screens are built and sit in open PR #7 on branch
`feat/harn-4739-coding-chat-ui`. Review left two Medium findings. This plan adds only their
repair, on the same branch and PR:

- A failed reload after the app returns no longer hides a turn that may still run. Stop stays.
  Send and Open in Terminal stay blocked until a reload succeeds.
- A long tool name no longer pushes the path or summary off the one-line tool card.

## Impact

- Code: `App/` (new `App/Coding/`, plus `App/Chat/`, `AppSession`, `RootTabView`),
  `Packages/ConductorCore/`, `project.yml` (two usage strings) and `README.md`.
- API consumed, all merged: `/api/v1/coding-chats` and sub-routes, `GET /api/tracker/v1/repos`.
- iOS asks for microphone and speech permission on the first tap of the mic button only.
- No server change. Terminals and the Conductor chat behave as before.
- Size: about 25 files and 2,500 lines, in one pull request. The repair touches 5 of them.
