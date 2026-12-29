# Fix iOS memory growth, streaming cost and Terminals polling

## Why

Opening a terminal in Peek can kill the app: a herdr session is asked for a 1000 x 1000 screen, and the app then lays out and stores all of it. The app also leaks network sessions on every terminal connect, re-reads every finished chat message on each streamed word, polls Terminals every 5 seconds whatever the Settings interval says, and repaints every bar when a badge count moves.

## What Changes

- Peek never lays out more than 240 columns x 120 rows. A herdr Peek asks the server for 160 x 50.
- A released `URLSessionTransport` closes both of its URL sessions. Every screen uses the one transport that `AppSession` owns.
- The terminal keeps 2,000 lines of scrollback instead of 5,000.
- A finished chat message is not parsed again while another message streams.
- Terminals follows the Auto-refresh setting: doubled in Low Power Mode, one fetch when Off.
- A badge-count change no longer rebuilds and re-applies the bar styling when the theme is unchanged.

No screen changes its look.

## Impact

- `ConductorCore`: `TerminalTarget.swift`, `TerminalWebSocketClient.swift`, `HTTPTransport.swift`, `ConductorAPIClient.swift`, and their tests.
- `App/`: the terminal host and screen model, the coding message row and thread, the Code tab, the session inbox, the theme store, the root tab view, and the initialisers that take a transport.
- No API, server, dependency or design-board change.
- With the default 30-second setting, the Terminals list refreshes every 30 seconds instead of every 5 (design R1).
