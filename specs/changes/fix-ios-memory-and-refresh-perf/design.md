# Design

## Context

Facts read at `origin/main @ 27ad9a5`:

- `TerminalWebSocketClient.connectNow()` asks for 1000 x 1000 in every Peek (`TerminalWebSocketClient.swift:92, 359-362`). A tmux observer ignores that size, but a herdr target is a PTY that the server opens at the requested size (`agentic-conductor` `terminal_bridge.py` `_start_pty` -> `terminal_pty.py` `_set_winsize`, `origin/main @ 16c6f7bfb`). `ready` then reports 1000 x 1000, and `TerminalHostController.peekFrameSize()` builds a frame and a grid of a million cells.
- `URLSessionTransport` owns two sessions and never invalidates them (`HTTPTransport.swift:84-120`). A `URLSession` holds its delegate until it is invalidated, so each dropped transport leaks both.
- The only app call that builds a throwaway transport is `TerminalScreenModel.swift:86`: the request builder makes a `ConductorAPIClient` without `transport:` on every connect and reconnect. Other call sites already pass one. The remaining `URLSessionTransport()` hits in `App/` are default arguments, which make this mistake easy to repeat.
- Each streamed delta publishes a new `CodingChatThreadCore.State`. `CodingChatThreadView` then rebuilds each visible `CodingMessageRow`, whose closures never compare equal, so its body runs `CodingToolGroups.group` and `MarkdownBlocks.split` again.
- `SessionInboxView` polls every 5 s. `CodingTabView.swift:80-101` already has the wanted loop (Settings interval, doubled in Low Power Mode, one fetch when Off) but runs it only on the Chats side.
- `RootTabView.swift:48-57` calls `ThemeStore.applyBarAppearance()` on both badge counts. That call walks every window's view and controller trees.

## Goals / Non-Goals

**Goals:** the six items of HARN-5010, in one PR, with no visual change.

**Non-Goals:** caching inside the live (streaming) message; `ForegroundPoller` or its users; the plain `ChatThreadView`; Fit sizes; server changes; new screenshots.

## Decisions

### D1 [planner-decided, H3] One Peek limit in ConductorCore: 240 x 120

Add to `TerminalSize` in `TerminalTarget.swift`:

- `static let peekLimit = TerminalSize(cols: 240, rows: 120)`
- `static let herdrPeek = TerminalSize(cols: 160, rows: 50)`
- `var clampedForPeek: TerminalSize`: cols in 2...240 and rows in 2...120. The lower bound is the client's existing `minimumDimension`.

`TerminalHostController.hydrate` stores `paneSize.clampedForPeek`. `peekFrameSize()` is the only reader of `paneSize`, so its frame is limited too. Fit does not read it.

*Why Core:* the App target has no unit tests, and the ticket asks for one on clamping.
*Rejected:* clamping in `TerminalWebSocketClient.handleReady`. It compares the real pane size with the phone size in Fit to decide on a claim.

### D2 [planner-decided, H3] Peek asks for the size the app can draw

In `connectNow()`, the `.peek` case picks the size from the target:

| Target | Request |
|---|---|
| `.external` with source `.herdr` | 160 x 50 |
| every other target | 240 x 120 (`peekLimit`) |

Remove `peekDimension`. Keep `maximumDimension` (1000): it bounds Fit.

The ticket fixes only the herdr value. The tmux value must follow the clamp. For an observer the server uses the requested size only to place the replayed cursor and to drop lines below it that do not fit (`terminal_bridge.py` `_observe_cursor_move`). If the app said 1000 and drew 240 x 120, the cursor would be wrong on a larger pane. For a pane inside the limit the replay is the same as today. No resize reaches tmux: an observer sends no size command.

*Rejected:* leaving tmux at 1000 x 1000, for that cursor error. This replaces D7 of `build-terminal-session-inbox`.

### D3 [planner-decided, H3] The transport finishes its tasks, then invalidates

`URLSessionTransport.deinit` calls `finishTasksAndInvalidate()` on `session` and `lineSession`.

`lines(_:)` returns a stream that does not hold the transport, so a stream can outlive it. Finishing lets that stream end normally, and its `onTermination` still cancels the task.

*Rejected:* `invalidateAndCancel()`, which would cut such a stream.

For the test, change `redirectDelegate` and `lineRedirectDelegate` from `private` to internal. The test file uses `@testable import ConductorCore`, holds weak references to both, releases the transport and waits for both to become nil.

### D4 No default transport below `AppSession`

Per the ticket, screens use `session.transport`.

- `TerminalScreenModel`'s request builder passes the `transport` it was given. It captures the value, not `self`.
- Remove the default `= URLSessionTransport()` from every initialiser in `App/` except `AppSession.init`, which owns the shared one, and from `ConductorAPIClient.init`. The compiler then rejects a call that forgets it. All other call sites, tests included, already pass a transport.

*Rejected:* fixing only the one call. The defaults caused the leak and new screens copy them.

### D5 [planner-decided, H3] Finished rows are Equatable

`CodingMessageRow` conforms to `Equatable` with a `nonisolated static func ==` over `message`, `rowIndex`, `expandedTools`, `groupOverrides` and `isLive`. The closures are left out: they only reach `@State` storage of the thread view, which stays the same. `storedRow(index:)` applies `.equatable()`. SwiftUI then skips the row's body on a delta, including the group, split and inline Markdown work.

- Make `isLive` a `let` without a default and pass `isLive: false` in `storedRow`, so the nonisolated `==` reads only constants.
- The live row does not use `.equatable()`: it changes on each delta.
- A theme change still repaints the row. `Theme` reads the `@Observable` `ThemeStore` inside the body, and that dependency does not go through `==`.
- Opening a tool or group changes the compared sets, so rows still update on a tap.

*Rejected:* a cache of parsed blocks keyed by message. Messages have no id, it needs eviction, and rows would still rebuild and parse inline Markdown.

### D6 [planner-decided, H3] One poll loop for the Code tab

Remove the `.task(id: scenePhase)` loop from `SessionInboxView`. In `CodingTabView`, drop the `side == .chats` condition, so its loop serves both sides. `PollKey` still contains the side, so a switch to Terminals fetches at once, as today. `SessionInboxView` has one caller, `CodingTabView`, which shares its appear and disappear moments.

This applies `session.refreshInterval`, the Low Power Mode doubling and the single fetch for Off to Terminals with no new code. The refresh button is unchanged. Remove the unused `scenePhase` from `SessionInboxView`.

*Rejected:* a second copy of the loop in `SessionInboxView`; moving it to `ForegroundPoller`, a wider change than the ticket.

### D7 [planner-decided, H3] Badge ticks touch only the known tab bars

`ThemeStore` remembers two things from the last `applyBarAppearance()`: the theme id, and weak references to the tab bars it styled (`NSHashTable<UITabBar>.weakObjects()`).

New `refreshBadgeAppearance()`, called by both badge `onChange` handlers in `RootTabView`:

1. If the theme id differs from the remembered one, or no remembered tab bar is alive, run `applyBarAppearance()`.
2. Otherwise set `badgeColor` on the items of the remembered bars. No appearance is built and no tree is walked.

The fallback covers a launch where the first pass ran before the tab bar existed. Theme and light/dark changes still call `applyBarAppearance()` directly. Mark both stored properties `@ObservationIgnored`.

*Rejected:* deleting the two handlers. The proxy probably covers rebuilt tab items (R3 of `ios-theme-parity-settings-tab`), but the handlers were added on purpose in commit `02c22e1`, and this keeps their effect.

### D8 Scrollback is 2,000 lines

`changeScrollback(2000)`, per the ticket. The server replays at most 2,000 lines (`agentic-conductor` `terminal_control.py:18`), so the first screen loses nothing.

### D9 Small-change bypass for the design board

No layout, text, colour or state changes, so no board is needed. The existing `ui-evidence` screenshots are the check: the PR compares them with the latest `main` run.

## Tests

Unit tests in `ConductorCore` only. D5, D6 and D7 live in the App target, which has no unit tests; they are checked by the build, the screenshot tests and review. No integration test is added.

## Reuse

| Found | Use |
|---|---|
| `TerminalSize` (`TerminalTarget.swift`) | extended with the Peek limits |
| `TerminalWebSocketClient.clampSize` | left as is: Fit bounds, 2...1000 |
| `CodingTabView` poll loop | reused for both sides; the copy in `SessionInboxView` goes |
| `ForegroundPoller` | left as is; it serves the chats and runs lists |
| `ThemeStore.applyBarAppearance` | reused as the fallback |
| `CodingToolGroups`, `MarkdownBlocks` | unchanged |
| `LoopbackRedirectServer` (tests) | reused for the stream test |

## Active siblings

- **HARN-5000** (iOS 26 opt-out and themed Peek/Fit control) edits `TerminalScreen.swift`, `ci.yml` and `AGENTS.md`. Only `TerminalScreen.swift` is shared, on different lines. No dependency.
- **HARN-5003** (Epic Chat) adds screens. No dependency. If this lands first, its new screens must pass `transport:`; the compiler reports any that do not.

## Risks / Trade-offs

- **R1** [A list up to 30 s old, or 120 s at the longest setting in Low Power Mode, may show a session as free after a desktop attached; it then opens in Fit and shrinks the desktop] -> Accepted: the ticket sets the interval. Arriving on Terminals and the refresh button fetch at once, and Peek restores the size.
- **R2** [A pane above 240 x 120 wraps or scrolls in Peek] -> Accepted by the ticket. Fit still works.
- **R3** [At the largest font, 240 x 120 is still a large view] -> Far below today's million cells. The ticket sets the limit.
- **R4** [`.equatable()` leaves a stale row if a new input is added to it] -> A comment on `==` says that each new non-closure input must be compared.

## Open Questions

None.
