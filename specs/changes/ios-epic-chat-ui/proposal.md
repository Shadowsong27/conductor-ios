# Proposal: ios-epic-chat-ui

## Why

Part 1 (HARN-5003, the epic chat data layer, PR #17) is on `main`. It added the models, client calls and
state machines for the epic chat, but no screen uses them. The operator still cannot open an epic's chat
on the phone. This change adds the screens.

## What Changes

- New epic chat screen: mode switch, context pill, thread, action cards, live row, queue, composer and
  read-only past sessions.
- New Brief & Log sheet (Policy and Decisions) and new Sessions sheet.
- Three ways in: an Epic Chats section on the Conductor tab, an Autopilot strip on Desk, and the epic rows
  of a project in Runs.
- The Conductor tab splits its chats into Conductor Chats and Decision Chats. Desk gets an open-count pill.
- Four small ConductorCore changes that the screens need (design D3 to D6).
- Seven new screenshots in each of two themes. The `ui-evidence` count goes from 31 to 45.

## Impact

- `App/` (new folder `App/Epic/`, small extensions of shared views), `UITests/`, `.github/workflows/ci.yml`
  (screenshot list and count only), `AGENTS.md`, and four ConductorCore files with their tests.
- No backend change, no new dependency, no change to an existing API call.
- Approved board: `docs/design/ios-epic-chat.html` on `main`.
