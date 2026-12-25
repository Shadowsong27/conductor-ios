## Context

Evidence: `conductor-ios` `origin/main` @ `79ee615`; `agentic-conductor` `origin/main` @ `00d216eee`, whose terminal code is the same as in the deployed build `2d77fdaa`; SwiftTerm `v1.21.0` source. `AGENTS.md` and `V1_SPEC.md` bind this plan. The scaffold (HARN-4698) is on `main`.

**UI board.** None exists. The live policy of epic HARN-4692 (native iOS app) says `ui_design_board: waived`: `item_updated` event, 2026-12-25T15:14:26Z. The daemon did not add its policy section to this run, so this plan read the event directly. The scaffold plan did the same. The look is therefore decided here.

**Server behaviour the client depends on** (`agentic-conductor`)

| Fact | Source |
|---|---|
| Frame order after connect: `meta`, binary replay, `ready`, then live binary output | `chatengine/terminal_bridge.py` `_read_stdout` |
| `meta` repeats the size the client asked for. `ready` carries the real pane size | same |
| With `observe=1` the pane is not resized, and output keeps the pane's own width | `terminal_bridge.py`, `hostd/terminals.py` `stream_target` |
| The observe replay places the cursor by wrapping lines at the requested width | `_observe_cursor_move` |
| `resize` and `claim` are ignored while observing. Input still reaches the pane | `_read_channel` |
| No frame tells the client that the pane size changed later | `_read_stdout` |
| `cols` and `rows` must be 2 to 1000 | `server/terminal_ws.py` `_parse_size` |
| The server pings every 25 s and closes with `idle` after two missed pongs | `hosts/terminal_stream.py` |
| A bad token is refused before the upgrade, so the client sees an HTTP error, not a frame | `terminal_ws.py` `_authenticate` |
| Any other refusal is an `error` frame after the upgrade, then a close | `_browser_route` |
| A native client sends no `Origin`, and the origin guard allows that | `server/auth.py` `origin_check` |
| A label has at most 64 characters of a fixed set. `cwd` must be absolute and normalized | `hosts/terminal_models.py`, `hostd/terminals.py` `_validate_cwd` |

**Checks run on 2026-12-25**

- The server's `_replay_payload` was run with a 200-column pane, a 180-character line below the cursor, and two viewer sizes. At 45x40 the cursor moves up 5 rows, which is right only for a 45-column screen. At 1000x1000 it moves up 2 rows, which is right for the pane.
- A `URLSessionWebSocketTask` adapter compiles in `swift:6.1` on Linux in Swift 6 mode. At run time Linux answers `WebSockets not supported by libcurl`. The real socket can therefore run only on macOS and iOS.

## Goals / Non-Goals

**Goals:** open any session from the phone, see its true screen, type or dictate into it, and return to a live screen after the phone sleeps.

**Non-Goals:** stopping external sessions (no endpoint); repository, worktree and bypass-permission options in New Session; scrolling the history of a full-screen program; saved prompt drafts; several open terminals at once; push notifications.

## Decisions

### Core package

**D1 [planner-decided, H3] The logic lives in `ConductorCore` as `@MainActor` classes with a `State` value and an `onChange` callback.** This is the `AppSessionCore` pattern. The app wraps each one in a small `ObservableObject`, as `AppSession` does.

```text
Sources/ConductorCore/
  Terminal/  TerminalTarget, TerminalSocket, TerminalWebSocketClient, TerminalInput
  Inbox/     SessionInboxSorter (extended), SessionInboxCore
App/Terminals/
  SessionInboxModel, SessionInboxView, NewSessionSheet
  TerminalScreenModel, TerminalScreen, TerminalHostView, TerminalKeybar
```

Rejected: an actor for the client, because every consumer is on the main actor and SwiftTerm needs input on the main thread.

**D2 [planner-decided, H3] The client sits on a small `TerminalSocket` protocol: `send`, `receive`, `close`.**
- A factory makes one socket per attempt from a `URLRequest`. Tests pass a fake socket. A `TerminalClock` protocol supplies the time and the sleeps, so tests do not wait.
- The real one wraps `URLSessionWebSocketTask` on an ephemeral session with cookies off, redirects refused and a 30 s request timeout. It reuses `NoRedirectDelegate` from `HTTPTransport.swift`, which becomes internal.
- When the upgrade fails with an HTTP status, it throws `refused(status:)`, read from `task.response`.
- `ConductorAPIClient` gains `terminalStreamRequest(target:cols:rows:observe:)`. It reuses the client's own headers and path encoding, and changes the scheme to `wss`. The token goes only in the `Authorization` header.

**D3 [planner-decided, H3] Phases of one connection.**

| Phase | Enters when | Input accepted |
|---|---|---|
| `connecting` | a socket opens | no |
| `hydrating` | the `meta` frame arrives | no |
| `live` | the `ready` frame arrives | yes |
| `waiting` | the connection was lost and a retry is due | no |
| `ended(reason)` | a final reason, see D5 | no |

- Binary data before `ready` is held. At `ready` the client emits one `hydrated(data, paneSize)` event, and after that `output(data)` events. The old screen stays visible until the new one is complete.
- `send` returns false when the phase is not `live`, and sends nothing. Late typing must not land in a session that changed meanwhile.
- Input is cut into chunks of at most 16,384 bytes. One queue per connection keeps the order.
- An unknown or unreadable text frame is ignored. An event from an old connection is dropped.

**D4 [planner-decided, H3] Backoff and keepalive values.**

| Value | Setting | Why |
|---|---|---|
| Retry delays | 0.5, 1, 2, 4, 8, then 15 s, without end while the app is active | The web client stops after 1, 2, 4 s (`terminal-stream.ts`). A phone loses its network for longer |
| Reset of the delay | at `ready` | A connection that never loads its screen is not a success |
| Attempt limit | 20 s from connect to `ready` | Longer than one 15 s server step |
| Own ping | every 10 s; no pong by the next one means lost | Same interval as the web client |
| Wake probe | one ping, 1.5 s to answer | The web client waits 4 s; a wake should feel instant |

Latency is the time from the client's own ping to its pong.

**D5 [planner-decided, H3] What ends a session and what retries.**

| Event | Result |
|---|---|
| Network loss, `closed: engine_lost`, `closed: idle`, attempt limit | retry |
| `error` with any code not listed below, such as `chat_engine_offline` or `too_many_streams` | retry, and show the server's reason |
| Upgrade refused with 401 or 403 | end: unauthorized. A retry would count towards the server's lockout |
| Upgrade refused with another status | retry |
| `closed: exited` | end: exited |
| `closed: detached` | end: detached. A retry would fight a person who detached it |
| `error`: `unknown_terminal`, `unknown_session`, `bad_terminal_id`, `bad_session_name`, `invalid_session_name`, `not_external`, `bad_frame` | end: refused, with the reason |

**D6 [planner-decided, H3] Waking up.** `reconnectIfNeeded()` runs when `scenePhase` becomes `.active`.
- `waiting`: connect now, and keep the retry count.
- `live`: probe (D4). With no pong, reconnect at once.
- `connecting` or `hydrating` for more than 5 s: start again.
- `ended(detached)`: connect. Other ended states: do nothing.

The menu's Reconnect and a tap on an ended pill call `reconnect()`, which starts a new connection from any phase.

`suspend()` runs on `.background`. It stops the timers and keeps the socket. Every reconnect keeps the current mode.

**D7 [planner-decided, H3] Peek asks for 1000 x 1000.** The stream then replays one line for each pane row, and the cursor is right for the pane. At `ready` the app sets its terminal to the pane size and feeds the replay. The size has no effect on tmux, because an observing client is attached with `ignore-size`.
- Rejected: asking for the phone's size, because wide output then breaks on a narrow screen.
- Rejected: attaching twice, first to learn the size, because it doubles the wait.

**D8 [planner-decided, H3] Changing mode.**
- Peek to Fit on a live stream sends `mode {observe: false}` and then `claim {cols, rows}` with the phone's size, as the ticket says.
- Fit to Peek sends `mode {observe: true}` and then reconnects with `observe=1`. The client must learn the pane's new size, and only `ready` carries it.
- A change while not live takes effect on a new connection, started at once if one was opening.
- In Fit, a changed phone size sends `resize`. After `ready`, the client sends `claim` when the pane size differs from the phone's.

**D9 [planner-decided, H3] First mode.** A session with `attached_clients` above 0 opens in Peek. Any other session, and a session just created, opens in Fit. The switch then belongs to the operator until they leave the screen. `InboxSession` gains `attachedClients` and `target`.

**D10 [planner-decided, H3] Input helpers, with the same bytes as the web client (`terminal-input.ts`).**
- `Esc` 1B, `Tab` 09, `^C` 03, `^L` 0C, `↵` 0D. The arrows are `ESC [ A` and `ESC [ B`, or `ESC O A` and `ESC O B` when the program asked for application cursor keys.
- The composer sends the text and then a separate `\r`. Line breaks become `\r`. When the program has bracketed paste on, the text is wrapped in `ESC [200~` and `ESC [201~`, so a line break does not submit early. Any escape character in the text is removed, so pasted text cannot close the wrapper.

**D11 [planner-decided, H3] `SessionInboxCore` loads both lists together.**
- Each list updates its own rows. When one fails, its last rows stay and one error line shows.
- An answer for old credentials is dropped, as `AppSessionCore` does. Changed credentials clear the list.
- `stop(id)` calls `DELETE`, then reloads. A 404 counts as stopped. A failed stop keeps its own error line, apart from the refresh error.
- `create` checks the label rule (64 characters, `A-Z a-z 0-9 space . _ : / @ + -`) and that `cwd` starts with `/`. Empty fields are omitted. Other server refusals show as text.
- Error text comes from `AppSessionCore.message(for:)`.

### App

**D12 [planner-decided, H3] SwiftTerm use.**
- A subclass of `TerminalView` drops replies that the emulator itself makes (`send(source: Terminal, data:)`). tmux already answers those queries, so a second answer would arrive as typed text.
- `allowMouseReporting` is off, so a finger scrolls and never clicks. `inputAccessoryView` is nil, because D16 supplies the keys. Scrollback is 5,000 lines; the server replays 2,000.
- On `hydrated`: `resetToInitialState()`, set the frame, feed the data.
- In Fit the terminal fills its container. In Peek its frame is the pane size times the cell size plus half a point, inside an outer scroll view that pans both ways. SwiftTerm derives its grid from its frame, so a fixed frame keeps the pane's grid. The cell size is `getOptimalFrameSize()` divided by the grid.
- A font change resets the application-cursor mode inside SwiftTerm. The host reads the mode first and restores it. In Peek a font change also reflows the grid, so the client reconnects once to load the screen again.
- Clipboard reads stay denied. A tapped link opens only when it is `http` or `https`.
- CoreText rendering stays on, which is SwiftTerm's default.

**D13 [planner-decided, H3] Font size.** One value for all sessions, in `UserDefaults` under `terminal.fontSize`. Default 12, range 6 to 24, step 1. A pinch applies and saves when it ends. Rejected: a size per session, because the phone screen does not change between sessions.

**D14 [planner-decided, H3] Gate and refresh.**
- `ServerGatedContent` in `RootTabView.swift` mixes the unpaired state with the placeholder list. Split it: `ServerGate` keeps the unpaired state, and `PlaceholderList` keeps the rest for Desk, Conductor and Runs. `TerminalsPanel` goes.
- The inbox reloads when it appears, on wake, on pull, and every 5 s while it is visible and the app is active. Automatic reloads stop after a 401 until the credentials change, and wait out a 429. The short interval keeps the Peek default in D9 honest.

**D15 [planner-decided, board waived] Session Inbox.** One sorted list on `background`, with `card` rows, 1 pt hairlines and 8 pt radius.

| Part | Look |
|---|---|
| Row line 1 | 6 pt dot, name, state text on the right |
| Row line 2 | monospaced and muted: preset or `external`, then folder name or window count, then `N attached` when above 0 |
| State text | `needs you · permission`, `question`, `y/n` or `reply`; `working · 12s`; `idle · 4m`; `shell`; `exited 0` |
| Colour | dot and state text amber for needs you, green for working, muted for the rest |
| Swipe | `Stop` in red, Conductor sessions that still run only. A dialog then asks "Stop <name>? The tmux session ends. This cannot be undone." |
| Toolbar | `+` for New Session, and the gear |
| Empty | "No sessions" with a New Session button |
| Loading, first time | native progress view |
| Failed refresh | rows stay, one `InlineErrorLine` on top |

An exited row does not open. New Session is a native `Form` in a sheet: tool picker (Claude Code, Antigravity, Codex, Pi Agent, Shell; Claude Code first), Label, Folder with the hint "Home folder when empty", and Start. An error shows in the sheet and keeps the input. After success the new session opens.

**D16 [planner-decided, board waived] Terminal screen.** Full height, tab bar hidden.

| Part | Look |
|---|---|
| Navigation bar | name, with monospaced latency below it when live |
| Mode switch | segmented control, `Peek` and `Fit`, in the bar |
| Menu | smaller and larger font, Reconnect, and Stop for Conductor sessions with the D15 dialog |
| Status pill | capsule over the top edge on `elevated`; takes no space and blocks no touches outside itself |
| Pill text | hidden when live; `Connecting…`, `Loading screen…`, `Reconnecting…`, with the server's reason when it gave one |
| Pill when ended | `Session ended`; `Disconnected · Tap to reconnect`; `Connection refused. Check the token in Settings. Tap to retry`; or the server's reason |
| Bottom pill | `↓ Bottom`, only while scrolled up |
| Keybar | one row on `card`: `Esc` `Tab` `^C` `^L` `↑` `↓` `Prompt` `↵`; 44 pt high; scrolls sideways when narrow; `↵` uses `primary` |
| Key press | light haptic; muted and inactive when not live |
| Composer | opens above the keybar: `TextEditor`, 16 pt text, 2 to 6 lines, Clear and Send |

Send clears the text only when the client accepted it. No state uses an alert, apart from the stop dialog. Every icon button has an accessibility label. A tap on the terminal opens the keyboard, and the keybar stays above it.

## Visual Delta

No board image exists. **Surfaces:** `background` for the list and the terminal, `card` for rows and keybar, `elevated` for pills and sheet controls. **Shared parts:** `Theme`, `InlineErrorLine`, native controls, 44 pt touch targets. **Removed:** the three Terminals count rows and that tab's "not in this build" line.

The repo has no render recipe, and the build hosts have no simulator. The last phase compares the views with D15 and D16 by reading the code, and the pull request says that no render was made.

## Reuse

| Found | Use |
|---|---|
| `TerminalControlFrame`, `ClosedReason` | as they are |
| `SessionInboxSorter`, `InboxSession` | extended with `attachedClients` and `target` |
| `ConductorAPIClient` | extended with the stream request; list, create and stop calls as they are |
| `NoRedirectDelegate` | made internal and shared |
| `AppSessionCore` | pattern copied; its error text reused |
| `ServerGatedContent` | split (D14) |
| `Theme`, `InlineErrorLine` | as they are |
| `StubTransport`, `ControlledTransport`, `Fixtures` | reused in tests |

The web client `terminal-stream.ts` is the behaviour reference. Nothing is shared with it, because it is TypeScript in another repository.

## Tests

Unit tests only, in `ConductorCore`. No integration test is needed: the wiring to SwiftTerm needs a simulator, which this repo's CI does not run. One test drives the real socket against the loopback server that `URLSessionTransportTests` already has. It is skipped on Linux, where the socket cannot run.

Linux command:

```text
docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
```

## Size

About 20 files, under the 40-file cap. The estimate of 2,300 lines is inside the range where a split is a guideline. It stays one change because the inbox has no use without the screen it opens. The core phases come first and are tested on their own.

## Risks / Trade-offs

- **R1** [The desktop is resized while the phone peeks: the picture breaks, because no frame reports it] -> Reconnect in the menu, a wake that reconnects, or a mode change loads it again. A backend frame would be needed for more.
- **R2** [After Peek to Fit, a plain shell may show old wrapping, because tmux sends no redraw] -> programs that redraw on resize fix it; otherwise `^L` or Reconnect.
- **R3** [App code compiles only in CI] -> push early, read the CI log, keep logic in the core.
- **R4** [Scrolling, keyboard, haptics, dictation and wake have no automated proof] -> the pull request lists them for the operator's first sideload.
- **R5** [`attached_clients` can be 5 s old, so a desktop that just attached could be shrunk] -> accepted; one tap on Peek gives the size back.
