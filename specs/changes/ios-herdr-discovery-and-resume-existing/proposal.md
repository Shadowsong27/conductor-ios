# Proposal: ios-herdr-discovery-and-resume-existing (HARN-4950)

## Why

The Conductor server now finds `herdr` sessions next to `tmux` sessions (HARN-4946). It can also
list the coding sessions already on the host and resume one by its session id (HARN-4948). The iOS
app shows neither. On the Terminals side, an operator cannot see or attach a `herdr` session or one
of its workspaces. On the Chats side, an operator cannot carry on an Antigravity, Codex or Claude
conversation that was started at a desk. The operator approved a board for both on 2026-12-28.

## What Changes

- **Terminals → Discovered on Host.** The Terminals side gets two sections, `Conductor` and
  `Discovered on Host`. The second lists `herdr` and `tmux` sessions from
  `GET /api/v1/terminals/external`, with `All | herdr | tmux` filter pills and their counts, and a
  `herdr` or `tmux` badge on each row. A `herdr` row expands to its workspaces (tabs, agents and
  agent status). `Attach` opens a live PTY over the existing terminal WebSocket with
  `source=herdr`. A workspace's `Focus` attaches with `workspace_id`. A toolbar ↻ refreshes the list.
- **Chats → Resume Existing.** The Chats side gets a `＋ New Chat | ↺ Resume Existing` strip. The
  Coding Chat sheet gets a `New | Existing` switcher and a full-width footer button.
- **Existing mode.** It loads `GET /api/v1/coding-chats/external`. It has a search and paste field,
  `All | Antigravity | Codex | Claude` pills, an `in herdr` badge, and a pick list. `Resume in
  Coding Chat` calls `POST /api/v1/coding-chats` with `resume_session_id` and the session's `cwd`.
  It then opens the new thread. A pasted id that is not in the list can still be resumed. The
  operator then names the harness and the folder.
- **Resumed thread.** The thread shows an `Imported external history · N messages` divider above
  the imported messages, and a `Resumed in Conductor Coding Chat` divider after them. The title
  line shows `<harness> · external <short id> · <folder>`. A chat this phone resumed gets a
  `resumed` badge in the Chats list.
- **Code switcher counts.** The `Chats | Terminals` switcher shows a count on each segment, as the
  board does.
- **Evidence.** New ConductorCore model, parsing and logic tests. Two new Simulator screenshots per
  theme (`code-sheet-existing` and `coding-thread-resumed`), for 23 in total. The updated
  `code-terminals` screenshot shows the discovered list. The approved board is copied byte for byte
  into `docs/design/`.

No breaking change. Older servers that send no `source` field keep working: a session with no
`source` reads as `tmux`.

## Impact

- `Packages/ConductorCore`: terminal and coding-chat models, `TerminalTarget`, API client, inbox
  sorting and a new resume-existing core, plus their tests.
- `App/`: Code tab, segmented switcher, Terminals list, Chats list, Coding Chat sheet, a new
  Existing view, thread view, UI fixtures.
- `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml` (screenshot list), `AGENTS.md`
  (screenshot count and board list), `docs/design/ios-discovery-and-resume.html` (new copy).
- Server contracts read, not changed: Shadowsong27/agentic-conductor HARN-4946 and HARN-4948 (both
  merged on `main`).
