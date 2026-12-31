# conductor-ios

Native SwiftUI + SwiftTerm iOS operator app for Agentic Conductor.

The repository contains:

- `Packages/ConductorCore/` — pure Swift package with the REST client, wire models, terminal control frames, Session Inbox sorter, credential store protocol and pairing verifier. It has no UIKit, SwiftUI or Security dependency.
- `App/` — the SwiftUI app shell (`ConductorMobile`): 17 Conductor Web themes (Light, Dark or System), five tabs (`Code`, `Desk`, `Conductor`, `Runs`, `Settings`) and the Settings tab (appearance, server connection, capabilities, push test and refresh preferences).
- `project.yml` — the XcodeGen source of truth for `ConductorMobile.xcodeproj`. Never commit the generated `.xcodeproj`.
- `Config/Base.xcconfig` — neutral bundle identifier; `Config/LocalSigning.xcconfig` (gitignored) holds personal signing values; `Config/Sideload.xcconfig` is the `Sideload` configuration the sideload script uses when a bundle identifier is given.
- `.github/workflows/ci.yml` — macOS CI for package tests, the unsigned simulator build and the sideload build.
- `docs/ci-runner-capacity.md` — what to do when a macOS CI job is cancelled before any step runs.

## Requirements

- Xcode 16.4 (SwiftTerm is pinned to `1.21.0`; the `1.99.x` tags need Swift 6.2).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
- Docker is only needed for the Linux package tests.

## Tests

macOS:

```bash
swift test --package-path Packages/ConductorCore
```

Linux (leaves no root-owned files in the checkout):

```bash
docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
```

Unsigned iOS Simulator build:

```bash
xcodegen generate
xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
```

The macOS CI job runs those checks plus the unsigned sideload build on every pull request and push to `main`.

## Server pairing (HTTPS only)

Pair with the server's `https://` address and a Bearer token in **Settings → Server Connection → Change server** (or **Connect server** on any tab that shows it). `http://` addresses are refused; use the HTTPS address published by the Conductor deployment. Pairing checks `GET /api/v1/auth/status` and then `GET /api/v1/mobile/summary`, and saves the URL and token in the Keychain only after both checks pass. The stored token is never displayed.

## Code tab

The **Code** tab is the first tab and is selected at launch. It lists Native Coding Chat sessions and runs coding turns from the phone. On a server without the Coding Chat capability it shows **Coding Chat is not on this server yet** with an **Open Terminals** button and makes no coding-chat request.

- **Chat list:** open chats first, each card showing the label, status (`running` in green, others muted), the last reply preview and `harness · folder · plan|build · age`. An amber dot marks a chat with an unseen reply, and the tab badge shows the unseen count. Closed chats sit in a collapsed **Closed (n)** section and open read-only. Swipe an idle chat to **Close** (the worktree is kept). Pull to refresh; the list polls while the app is active and stops in the background.
- **New chat:** the compose button opens a sheet to choose the tool (`Claude Code`, `Antigravity` or `Codex`), the workspace (repository with a worktree, new folder or existing folder), model and effort when the server offers them, and an optional label. The mode follows the workspace: a repository with a worktree or a new folder builds; an existing folder, or a repository without a worktree, plans. **Start** creates the chat and opens its thread.
- **Thread:** streamed replies render Markdown blocks (headings, bullet and numbered lists, quotes, tables, rules, monospaced code blocks with a copy button). Consecutive tool calls form one collapsible group card, collapsed by default, with a summary header ("4 steps · 3 reads, 1 command"); tapping the group expands its rows and each row expands to its details. While a turn runs, a status row under the transcript shows what is happening and an elapsed timer. The controls bar above the composer sets the model and effort for the next turn, shows **Hide keyboard** while the composer has focus (dragging or tapping the transcript also dismisses it), and the composer stays editable while a turn runs; Send is replaced by a red **Stop**. A closed chat shows **This chat is closed.** instead of the controls.
- **Open in Terminal:** the toolbar terminal button hands off to a tmux terminal when the chat has a session and no turn is running.

## Terminals (inside Code)

**Terminals** is a side of the **Code** tab, next to **Chats**. It works even on a server without Coding Chat. It is the primary operator screen.

- **Session Inbox:** combines Conductor-managed sessions and external host tmux sessions in one list, sorted `needs_you` (amber, with the attention reason) → `working` → `idle` → `shell` → exited. Pull to refresh, swipe a running Conductor session to **Stop** (with confirmation), or tap **+** to start a new session (`Claude Code`, `Antigravity`, `Codex`, `Pi Agent` or `Shell`, with optional label and folder; empty folder means the home folder).
- **Native terminal:** opens with SwiftTerm, silent reconnect on loss, and a foreground wake probe. The touch keybar provides `Esc`, `Tab`, `^C`, `^L`, arrow keys, `Prompt` and return; **Prompt** opens a multi-line composer that works with iOS dictation and sends the text plus return. Font size is persisted in `terminal.fontSize` (6–24, default 12); pinch or the terminal menu changes it.
- **Peek vs Fit:**
  - **Peek** attaches as an observer (`observe=1`, `ignore-size`) so the phone can view a wide desktop session without resizing the desktop's tmux window. It asks for a 160×50 replay for a herdr session and 240×120 for any other, and the display is limited to 240×120. A session that already has a client attached opens in Peek.
  - **Fit** is phone control: it claims the pane at the phone's grid so the session fits the screen. Newly created sessions and sessions with no attached client open in Fit, and switching from Peek to Fit sends `mode {observe: false}` followed by `claim` with the phone's grid.

Two limits are known and accepted: if the desktop is resized while the phone is peeking, no server frame reports the new pane size, so the picture stays stale until a mode switch, Reconnect, or a wake that reconnects reloads it. After switching from Peek to Fit, a plain shell can show earlier wrapping because tmux sends no redraw; programs that redraw on resize fix it themselves, otherwise press `^L` or use Reconnect.

## Runs & Roadmap tab

The **Runs** tab has a segmented switch between **Runs** and **Roadmap**.

- **Runs:** lists runs in three sections: **Needs you** (escalated runs or runs waiting on input, oldest first), **Running** (newest first) and **Recent** (newest finished first). A paused dispatch shows a yellow-bordered **Dispatch paused** banner with the reason. Service health is one compact line (`All services OK`, or the first degraded/offline service); tap it to see each service's `label · status · reason`. Tap a row with a pull request to open it in Safari.
- **Stop and Hand over:** only a live running row offers these actions, through a trailing swipe or a long-press menu. Each asks for confirmation first. **Stop** ends the attempt and holds the item in the Inbox; **Hand over** lets the server choose another host for the next attempt (`target_host: null`). The result appears as one line under the banner and clears on the next reload.
- **Roadmap:** the project pill in the nav bar (for example `CND ▾`) opens the project list and remembers the project you last viewed. The nav bar shows **N running**. The filter chips **All**, **Needs you**, **Autopilot**, **Standard** and **Paused** show live counts. All groups epics Autopilot, then Standard, then Paused, with waiting epics first. Each epic card shows its key, title, done/total, mode, running count and a **Chat** button with an amber badge for waiting decisions. Open features show a status pill and `after KEY` blocker chips, and **N tasks** expands their tasks. Finished features collapse under **✓ N done**. **Unplaced / Intake** sits at the bottom. Tapping an epic, feature or task opens its Ticket Quick-View. A Plane project keeps the plain epic list. The Roadmap pulls to refresh and does not auto-poll.
- **Refresh:** Runs polls only while the tab is visible and the app is active, using the **Auto-refresh** interval (default 30 s). Coming back to the tab or app refreshes at once (unless a refresh started under 2 s ago), Low Power Mode doubles the interval, and polling stops in the background. Pull to refresh also works.

## Settings

The **Settings** tab has four sections:

- **Appearance:** the Light, Dark or System mode switch, and the 17-theme picker with four-colour swatches.
- **Server Connection:** connection status and host, server version, chat engine, **Change server** and **Forget server**. While unpaired it shows **Not connected** and **Connect server**.
- **Capabilities:** whether auth is required and whether the server supports terminal observe, the ready frame and agent state (shown while paired).
- **Notifications & Refresh:** **Test Push Alert** calls `POST /api/v1/notifications/test` and shows the result. The server needs a push webhook configured (ntfy or Discord) for the alert to arrive; otherwise it reports that no push webhook is set. **Auto-refresh** (`Off`, `15 s`, `30 s`, `60 s`) and **Runs window** (`24 hours`, `7 days`) are stored in `UserDefaults`; polling pauses in the background and slows in Low Power Mode.

## Signing

Copy the example signing file and fill in your personal team and bundle identifier:

```bash
cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig
```

Edit `Config/LocalSigning.xcconfig`:

```xcconfig
DEVELOPMENT_TEAM = YOURTEAMID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.conductormobile
```

`Config/LocalSigning.xcconfig` is gitignored. The same values can also be passed as environment variables: `DEVELOPMENT_TEAM` wins over the file's team. The bundle identifier precedence is: the script's `PRODUCT_BUNDLE_IDENTIFIER` environment value, then the file's value, then `com.example.conductormobile`. The script's value wins through the `Sideload` configuration, which passes it as `CONDUCTOR_BUNDLE_ID` so Swift package resource bundles keep their own identifiers.

A direct `xcodebuild` call that passes `CONDUCTOR_BUNDLE_ID` must also use `-configuration Sideload`; otherwise the override is ignored.

## Sideload builds

Unsigned `.ipa` (for Xcode / SideStore):

```bash
./scripts/build-sideload.sh
```

Writes `build/ConductorMobile-unsigned.ipa` with `Payload/ConductorMobile.app` inside.

Personal-team signed `.ipa` (`DEVELOPMENT_TEAM` is read from the environment, or from `Config/LocalSigning.xcconfig` when the environment variable is empty):

```bash
./scripts/build-sideload.sh --signed
```

Or pass the values in the environment:

```bash
DEVELOPMENT_TEAM=YOURTEAMID PRODUCT_BUNDLE_IDENTIFIER=com.yourname.conductormobile \
  ./scripts/build-sideload.sh --signed
```

Writes `build/ConductorMobile-signed.ipa`. Set `DEVICE_ID` to install the signed app on a connected device with `xcrun devicectl`.

After a build the script prints the `.ipa` path, its size, the next steps and a reminder that free Apple ID signatures expire after **7 days**; re-sign and reinstall before then to keep the app running.

## Notes

- Xcode 26 may not have the Metal toolchain that SwiftTerm needs. If the build asks for it, run `xcodebuild -downloadComponent MetalToolchain`.
- Keychain items can survive an app uninstall. If a previous pairing remains after deleting the app, open Settings and use **Forget server** to remove it.
