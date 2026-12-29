# Proposal: coding-chat-controls-and-queue (HARN-4957)

## Why

The Coding Chat thread still picks the model and effort with two bare menus, shows nothing about how full the
context window is, and blocks the composer while a turn streams. The merged HARN-4909 backend now serves the
model catalogue without a chat (`GET /api/v1/coding-chats/options`), the chat's token usage and context window
(`usage` on every chat view), a compact turn (`POST .../compact`), and a server message queue (a send while a
turn runs answers `state: queued`; `DELETE .../queue/{message_id}` removes one). The approved board
(`docs/design/ios-ux-overhaul.html`, board commit `c94dcb72`) draws the client side of all of it: the model pill
and Model & Effort sheet, the context ring pill and Context sheet with a Compact button, and queued follow-up
cards under the live turn. This change builds that board region (wave 4b).

## What Changes

- **Options without a chat.** A new client call reads `GET /api/v1/coding-chats/options`. The New Coding Chat
  sheet loads it on open, instead of reading the options of the first listed chat (and getting none when the
  list is empty).
- **Model & Effort pill and sheet.** The composer bar's two menus become one pill (model + effort tag) that
  opens a bottom sheet: one card per model of the chat's harness, and an effort segmented control. The same
  sheet opens from a model row in the New Coding Chat sheet.
- **Usage in ConductorCore.** `CodingChatSummary` decodes `usage` (tokens, cost, context tokens and window).
  Pure helpers give the context percent and the sheet's text lines.
- **Context ring and Context sheet.** The thread's navigation bar shows a ring pill with the context percent.
  Tapping it opens a Context sheet: the window bar and numbers, cache hit, turns and cost, the chat's
  repository, branch, workspace and harness, and a "Compact context" button that posts `POST .../compact` and
  follows the compact turn.
- **Queue while streaming.** The composer stays active while a turn runs ("Queue a follow-up…") with a separate
  Stop button. A send during a turn is queued by the server; queued messages show as cards with a "Queued" pill
  and a × that deletes the message. Stop puts the queued texts back in the composer, as Conductor Web does.
- **Tests and snapshots.** ConductorCore unit tests for options, usage decoding, compact and the queue
  lifecycle. Three new Simulator screenshots per theme: `coding-model-sheet`, `coding-context-sheet`,
  `coding-thread-queued`. CI's screen list and `AGENTS.md`'s PNG count are updated.

## Impact

- `Packages/ConductorCore`: `Models/CodingChatModels.swift`, `Networking/ConductorAPIClient.swift`,
  `Chat/CodingChatThreadCore.swift`, `Chat/CodingChatsCore.swift`, new `Chat/CodingUsageText.swift`; tests.
- `App/Coding/*`: thread view and model, chats model, New Coding Chat sheet, new `ModelEffortSheet.swift`,
  `CodingContextSheet.swift`, `QueuedMessageCard.swift`. `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`,
  `.github/workflows/ci.yml`, `AGENTS.md`.
- No server change: every route is already on `agentic-conductor` `main`.
- Builds independently of HARN-4950 (Code tab discovery + Resume Existing). Both edit the New Coding Chat sheet
  and the screenshot list; whichever merges second rebases, keeps both flows and sets counts to `main` + 6.
