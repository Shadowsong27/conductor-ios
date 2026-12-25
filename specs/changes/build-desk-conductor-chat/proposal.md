## Why

The Desk and Conductor tabs of the iOS app still show placeholder counts. The operator cannot answer a waiting decision or talk to Conductor from the phone, so every decision still needs a laptop. This change (HARN-4713, wave 4a of epic HARN-4692) makes both tabs work natively.

## What Changes

- `ConductorCore` gains models for Desk decisions, Conductor chat refs, sessions, messages and queued messages. Decoding is forward compatible: unknown fields are ignored, and optional or new fields fall back to defaults.
- `ConductorAPIClient` gains the Desk calls (list decisions, answer, read/open/continue a decision chat) and the Conductor chat calls (list open chats, read a session, send a message, stop a turn, start a new main chat).
- `HTTPTransport` gains a call that returns as soon as a reply turns into an NDJSON stream. A send therefore never waits for the whole agent turn.
- `ConductorCore` gains three view-model cores: `DeskCore` (decision list and answer), `ChatThreadCore` (one chat: read, send, poll, stop) and `ConductorChatsCore` (open chat list and new main chat).
- The app gets a native Desk tab (list, decision detail, answer, follow-up chat) and a native Conductor tab (chat list, chat thread, new chat). Both replace their placeholder count rows. The Desk tab shows the waiting count as a badge.
- Unit tests in `ConductorCore` for decoding, the new client calls, and the three cores.

## Impact

- Code: `Packages/ConductorCore/` (models, networking, new `Desk/` and `Chat/` folders, tests) and `App/` (new `Desk/` and `Conductor/` folders, `RootTabView.swift`).
- APIs used, all on `agentic-conductor` `main`: `/api/v1/conductor/desk/decisions*`, `/api/v1/conductor/chats`, `/api/v1/conductor/sessions/{id}*`, `/api/v1/conductor/all/sessions`. No backend change.
- Depends on HARN-4700 (terminal screen and Session Inbox), which splits `ServerGatedContent` and shares `NoRedirectDelegate`. This change builds on that split.
- No new package dependency. CI stays as it is.
