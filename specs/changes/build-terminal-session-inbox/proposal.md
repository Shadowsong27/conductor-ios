## Why

The app can pair with a server, but its Terminals tab shows only three counts. The operator needs to see which session waits for them, open it on the phone, answer it, and come back later without a reconnect dialog and without shrinking the desktop window.

## What Changes

- Add a terminal stream client to `ConductorCore`: connect, load the screen, send input, keep alive, reconnect silently, and switch between Peek and Fit.
- Add session list logic to `ConductorCore`: load, sort, stop and create sessions.
- Replace the Terminals placeholder with the Session Inbox, a New Session sheet and a swipe to stop.
- Add the terminal screen: SwiftTerm view, status pill, Peek and Fit switch, font size, scroll-to-bottom pill, touch keybar and prompt composer.
- Add unit tests for the stream client, the input helpers and the session list logic.

## Impact

- `Packages/ConductorCore` and `App/`. The other three tabs keep their content.
- No backend change, no second repository and no new dependency. SwiftTerm `1.21.0` is already linked.
- About 20 files and 2,300 lines, tests included.
