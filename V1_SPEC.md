# V1_SPEC.md — Conductor Mobile Native (iOS)

## North Star
Native iOS operator app covering the full main operator user journey over Conductor's HTTPS/WSS APIs — eliminating iOS SSH drop/reconnect friction and unifying Desktop SSH (`conductor term`) and Mobile sessions on `ccuser`'s host `tmux` server.

## Design Decisions (Locked)
- **Transport:** HTTPS REST + WSS binary/JSON frames on port 443 (`Authorization: Bearer <token>`, `X-Actor-Kind: human`, `X-Actor-Id: ios-operator`). No raw SSH, no UDP/Mosh.
- **Auth:** Server base URL + Bearer token stored in iOS Keychain; verified via `GET /api/v1/auth/status` (supports `Authorization: Bearer <token>` without cookies). Optional server profile switching.
- **Sideload-First:** Free Apple ID compatible (`XcodeGen` `project.yml`, unsigned `.ipa` + `scripts/build-sideload.sh` for Xcode / SideStore). Push notifications use Conductor's opt-in ntfy/Discord webhook route (`POST /api/v1/notifications/test`) rather than requiring paid APNs.
- **UI Design Boards:** Waived — follow native iOS HIG + Conductor dark/zinc palette directly.

## Verified Conductor Backend Contracts (on `Shadowsong27/agentic-conductor` `main`)

### 1. Bootstrap & Auth
- `GET /api/v1/auth/status` -> `{auth_required, authenticated, ...}` (accepts `Authorization: Bearer <token>`)
- `GET /api/v1/mobile/summary` -> `{server: {daemon_version, auth_required, chat_engine_connected, chat_engine_name}, counts: {desk_waiting, running_runs, terminals_running, terminals_needs_you, terminals_working}, desk_preview: [{id, kind, card_kind, title, epic_key, project_key, score, oldest_filed_at}], projects: [{id, key, title}], capabilities: {terminal_observe, terminal_ready_frame, terminal_agent_state}}`

### 2. Terminals & Live Session Inbox
- `GET /api/v1/terminals` -> Conductor-managed tmux sessions (`id`, `tmux_session`, `label`, `preset` [`claude|agy|codex|pi|shell`], `cwd`, `worktree_path`, `repo_id`, `status`, `attached_clients`, `created_at`, `agent_state` [`working|needs_you|idle|shell|unknown`], `attention_reason` [`permission|question|yes_no|turn_finished|null`], `pane_command`, `last_activity_at`).
- `GET /api/v1/terminals/external` -> External host tmux sessions (with `agent_state`, `attention_reason`, `pane_command`, `last_activity_at`).
- `POST /api/v1/terminals` -> Create session (`{preset, repo_id?, cwd?, worktree?, bypass_permissions?, label?}`).
- `DELETE /api/v1/terminals/{terminal_id}` -> Stop session.
- **Terminal WebSocket Stream:**
  - `WSS /api/v1/terminals/{terminal_id}/ws?cols=<c>&rows=<r>&observe=<0|1>`
  - `WSS /api/v1/terminals/external/{name}/ws?cols=<c>&rows=<r>&observe=<0|1>`
  - Binary frames: raw PTY UTF-8 bytes (input chunked <= 16 KiB; max 64 KiB).
  - Text frames (strict JSON `type` discriminator):
    - Client -> Server: `resize {cols, rows}`, `claim {cols, rows}`, `mode {observe: bool}`, `ping`, `pong`
    - Server -> Client: `meta {session, cols, rows}`, `ready {cols, rows}` (marks end of tmux screen replay), `ping`, `pong`, `closed {reason: exited|detached|engine_lost|idle}`, `error {code, reason}`
  - **Mobile Foreground Resume Rule:** On iOS `scenePhase == .active`, silently reconnect the WebSocket (preserving observe/control mode), hydrate screen until `ready` frame arrives, and clear any subtle status pill — never block the user with a modal reconnect dialog.
  - **Mobile Resize Guard:** Default or toggleable `observe` mode (`observe=1`) lets the user peek at a wide desktop SSH session without resizing the desktop tmux window; toggling to "Control / Fit Phone" sends `{"type":"mode","observe":false}` + `{"type":"claim","cols":...,"rows":...}`.

### 3. Main Operator Journey Tabs (Native SwiftUI)
1. **Terminals & Session Inbox (Primary):** Priority-sorted live list (`needs_you` -> `working` -> `idle` -> `shell`, Conductor + external tmux), New Session sheet (`agy`/`claude`/`codex`/`pi`/`shell`), native SwiftTerm view with touch keybar (`Esc`, `Tab`, `^C`, `^L`, `↑`, `↓`, `Enter`), native multi-line iOS dictation Prompt Composer, font-size/pinch zoom, observe vs. fit-phone toggle, and silent foreground auto-resume.
2. **Desk:** Live waiting decisions (`GET /api/v1/conductor/desk/decisions`), plain-English brief + context bullets + recommended option, one-tap Answer (`POST /api/v1/conductor/desk/decisions/{id}/answer`), and per-decision follow-up chat (`GET/POST /api/v1/conductor/desk/decisions/{id}/chat`).
3. **Conductor Chat:** Native chat list & messaging (`GET /api/v1/conductor/chats` + session endpoints) for asking Conductor questions or kicking off work on the go.
4. **Runs & Projects:** Active runs (`GET /api/v1/runs`, `GET /api/v1/state`, stop/hand-over controls), project/epic status (`GET /api/tracker/v1/projects`, items), and Settings (server URL/token Keychain pairing, connection health, push webhook test via `POST /api/v1/notifications/test`).
