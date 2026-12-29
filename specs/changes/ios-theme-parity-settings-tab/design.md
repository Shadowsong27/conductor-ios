# Design: ios-theme-parity-settings-tab

Read at `conductor-ios` `origin/main @ ae17103`, `agentic-conductor` `origin/main @ 44c07c5`, `ui` `origin/main @ c202aec`, and the board commit `c94dcb7`.

## Context

- `App/Theme.swift` holds ten static dark colours. 23 files read them. Dark is forced in three places: `RootTabView`, `ConductorMobileApp` and `UIUserInterfaceStyle: Dark` in `project.yml`.
- `TerminalHostView.swift` hardcodes the terminal background and text colour and never sets ANSI colours.
- `RootTabView` has five tabs (Code, Terminals, Desk, Conductor, Runs). A gear on each opens `PairingSettingsSheet`, which mixes pairing with settings.
- CI (`macos-15`, Xcode 16.4) runs the core tests, a generic Simulator build and the sideload build. A run takes about four minutes. There is no app test target.
- The build hosts are Linux. They can run the `ConductorCore` tests in Docker, but only CI can compile or render the app.

**Approved board:** `docs/design/ios-ux-overhaul.html` on `docs/ios-ux-overhaul-board` at `c94dcb7`. The ticket names it as approved. This change copies it to the same path.

## Goals / Non-Goals

**Goals:** the 17 web themes with the web's selection rules; the board's surfaces on every screen; a themed terminal; five tabs with no More tab; a Settings tab; named screenshots on every pull request.

**Non-Goals:**

- Chat reading changes: Markdown blocks, tool groups, live status row, keyboard collapse, removal of Plan/Build and dictation. HARN-4902 owns them.
- Chat controls: model sheet, context ring and sheet, repo/branch subtitle, message queue, New Coding Chat sheet layout. HARN-4903 owns them.
- The web's "Always dark" terminal switch. The ticket does not name it.
- Pixel comparison against stored reference images. The ticket asks for evidence, not a gate on pixels.

## Decisions

### D1. The theme catalogue lives in `ConductorCore` [planner-decided, H3]

New `Sources/ConductorCore/Theme/ThemeCatalog.swift` holds plain values with no SwiftUI: `ThemeID` (raw value = web id), `ThemeKind`, `ThemeMode`, an RGB value type with `mix`, `ThemePalette`, the ordered 17-entry catalogue, and `ThemeSelection`. `AGENTS.md` puts view-model logic in the core, and Linux tests can then cover it.

`ThemeSelection` (`mode`, `light`, `dark`) follows `packages/ui/src/lib/state.ts` in the `ui` repo:

- `resolve(systemIsDark:)` returns the dark theme or the light theme. System follows the phone.
- `select(id)` sets the slot of that theme's kind. In Light or Dark mode it also switches the mode to that kind. In System mode the mode stays System.

`AppPreferences` stores three strings: `theme.mode`, `theme.light`, `theme.dark`. The web keys have the same suffixes. A missing or unknown value, or a theme of the wrong kind, gives the default.

*Rejected:* a JSON file in the app bundle (a runtime parse that can fail); a registry in `App/` (no Linux tests).

### D2. Colour values come from `index.css`, not from the board

Values (hex, no `#`), read from `frontend/src/index.css`. Copy them exactly.

| Theme | sidebar | background | card | popover | foreground | muted-foreground | border | accent | primary | primary-foreground | code | success | warning | destructive | comment-processing |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `notion-light` | f2f2ef | fafaf9 | ffffff | ffffff | 37352f | 6b6964 | e6e6e3 | efefed | 2383e2 | ffffff | f7f6f3 | 0f7b6c | d9730d | d44c47 | 2383e2 |
| `obsidian-light` | efefef | f8f8f8 | ffffff | ffffff | 222222 | 5c5c5c | dfdfdf | ebebeb | 7c4ddb | ffffff | f5f5f5 | 448361 | d9730d | e93147 | 086ddd |
| `solarized-light` | e9e2ce | f5eed9 | fdf6e3 | fffcf2 | 4b6067 | 586568 | dfd7be | e6dfca | 268bd2 | fdf6e3 | eee8d5 | 859900 | cb4b16 | dc322f | 268bd2 |
| `catppuccin-latte` | dce0e8 | e6e9ef | eff1f5 | f8f9fc | 4c4f69 | 5c5f77 | ccd0da | dce0e8 | 8839ef | eff1f5 | e6e9ef | 40a02b | fe640b | d20f39 | 1e66f5 |
| `gruvbox-light` | eadbb2 | f4e8c4 | fbf1c7 | fff8dc | 3c3836 | 665c54 | d9c79a | ebdbb2 | af3a03 | fbf1c7 | f2e5bc | 79740e | d65d0e | cc241d | 076678 |
| `rose-pine-dawn` | efe6dc | f5eee6 | faf4ed | fffaf3 | 575279 | 65607e | e5dacd | f2e9e1 | 907aa9 | faf4ed | f2e9e1 | 286983 | d7827e | b4637a | 56949f |
| `notion-dark` | 141414 | 191919 | 212121 | 2a2a2a | e0e0e0 | a6a6a6 | 303030 | 2c2c2c | 529cca | 191919 | 252525 | 4dab9a | ffa344 | ff7369 | 529cca |
| `obsidian-dark` | 161616 | 1d1d1d | 252525 | 2e2e2e | e0e0e0 | a8a8a8 | 363636 | 303030 | a88bfa | 1e1e1e | 262626 | 6dbb8a | e9973f | fb464c | 4a9eff |
| `solarized-dark` | 00212b | 002b36 | 073642 | 0f424f | a3b2b2 | 97aab0 | 164e5c | 0b404d | 2aa2e6 | 002b36 | 073642 | 859900 | cb4b16 | dc322f | 268bd2 |
| `catppuccin-frappe` | 232634 | 292c3c | 303446 | 3a3f54 | c6d0f5 | b5bfe2 | 454a60 | 414559 | ca9ee6 | 303446 | 292c3c | a6d189 | ef9f76 | e78284 | 8caaee |
| `catppuccin-macchiato` | 181926 | 1e2030 | 24273a | 2e324a | cad3f5 | b8c0e0 | 3b405a | 363a4f | c6a0f6 | 24273a | 1e2030 | a6da95 | f5a97f | ed8796 | 8aadf4 |
| `catppuccin-mocha` | 11111b | 181825 | 1e1e2e | 292a3d | cdd6f4 | bac2de | 36384d | 313244 | cba6f7 | 1e1e2e | 181825 | a6e3a1 | fab387 | f38ba8 | 89b4fa |
| `gruvbox-dark` | 1d2021 | 242424 | 2c2c2c | 373533 | ebdbb2 | bdae93 | 45403d | 3c3836 | fe8019 | 282828 | 1d2021 | b8bb26 | fe8019 | fb4934 | 83a598 |
| `rose-pine` | 14121e | 191724 | 211f30 | 2b283f | e0def4 | a9a5c2 | 35314a | 26233a | c4a7e7 | 191724 | 1f1d2e | 9ccfd8 | ea9a97 | eb6f92 | 3e8fb0 |
| `nord` | 242933 | 2b303b | 333947 | 3d4455 | eceff4 | b4bccd | 464e61 | 3b4252 | 88c0d0 | 2e3440 | 3b4252 | a3be8c | d08770 | bf616a | 81a1c1 |
| `dracula` | 1c1d26 | 232530 | 2b2d3b | 353849 | f8f8f2 | b8bbd4 | 44475a | 343746 | bd93f9 | 282a36 | 21222c | 50fa7b | ffb86c | ff5555 | 8be9fd |
| `tokyo-night` | 13141c | 1a1b26 | 222433 | 2b2e42 | c0caf5 | a9b1d6 | 363b54 | 292e42 | 7aa2f7 | 1a1b26 | 16161e | 9ece6a | ff9e64 | f7768e | 7aa2f7 |

`comment-processing` is only an input to the terminal colours (D4). Names and order come from `packages/ui/src/lib/themes.ts` and match the board's list, including `Catppuccin Frappé`, `Rosé Pine Dawn` and `Rosé Pine`.

The board differs from `index.css` in three places, and `index.css` wins because the ticket calls it canonical:

| Token | Board | `index.css` |
|---|---|---|
| `catppuccin-frappe` code | 232634 | 292c3c |
| `catppuccin-frappe` primary-foreground | 292c3c | 303446 |
| terminal background, all light themes | 1c1d24 | light, derived (D4) |

### D3. `Theme.x` stays the call-site API, backed by an observable store [planner-decided, H3]

New `App/ThemeStore.swift`: a `@MainActor @Observable` class with one `shared` instance. It holds the `ThemeSelection` and whether the system is dark, exposes the resolved theme and palette, and writes changes to `AppPreferences`.

`Theme` becomes a `@MainActor` enum of computed properties that read `ThemeStore.shared`. SwiftUI tracks an `@Observable` property read in a `body`, also through a static accessor, so a view repaints when the theme changes. Most call sites stay as they are.

| Property | Token | Use |
|---|---|---|
| `sidebar` | sidebar | navigation bar, tab bar, switcher strip, chat composer bar, terminal key bar |
| `background` | background | screen canvas, switcher track |
| `card` | card | rows, form rows, composer box |
| `popover` | popover | sheets, floating pills over the terminal |
| `accent` | accent | inactive fills, neutral capsules |
| `code` | code | code blocks |
| `border` | border | every 1 pt line |
| `foreground`, `mutedForeground` | same | text |
| `primary`, `primaryForeground` | same | accent and the text on it |
| `needsYou`, `success`, `destructive` | warning, success, destructive | status |

`elevated` is removed. `needsYou` keeps its name: `AGENTS.md` uses that word, and it is the `--warning` token. Radii stay 8 and 6, plus `Capsule`.

The global helpers `countColor` and `chatEngineColor` need `@MainActor`.

*Rejected:* an environment value read in each view (about 200 call-site edits for the same result); `UIColor` dynamic providers (they react to light/dark, not to a change between two dark themes).

**Appearance of system controls.** The store sets `overrideUserInterfaceStyle` on every window: unspecified, light or dark. This covers sheets, alerts, menus and the keyboard. Remove both `.preferredColorScheme(.dark)` calls and `UIUserInterfaceStyle` from `project.yml`. The root view passes its `colorScheme` to the store, at first appearance and on change. For the first frame the store reads the current system trait.

**Tab bar badge.** SwiftUI has no badge colour. The store sets `UITabBarItem.appearance().badgeColor`, and the `badgeColor` of live tab bar items, to the warning colour.

### D4. Terminal colours follow the web mapping

New `Sources/ConductorCore/Theme/TerminalPalette.swift` ports `paletteFromTokens` from `frontend/src/lib/terminal-palette.ts`. The token rules are in `index.css` lines 904-971.

- `catppuccin-frappe` and `tokyo-night` have explicit `--term-*` values. Copy them.
- The other 15 themes derive them. A mix is per channel on sRGB bytes, rounded:
  - bg = 76% sidebar + 24% border; fg = foreground; muted = muted-foreground; border = border
  - cyan = 55% comment-processing + 45% success; purple = 65% primary + 35% destructive
  - green = success; amber = warning; red = destructive; blue = comment-processing
- ANSI 0-7: border, red, green, amber, blue, purple, cyan, fg. ANSI 8-15: muted, then each of red, green, amber, blue, purple, cyan as 80% colour + 20% fg, then fg.
- Cursor = fg, text under the cursor = bg, selection = 30% cyan + 70% bg.

`TerminalHostController.apply(palette:)` sets `nativeForegroundColor`, `nativeBackgroundColor`, `caretColor`, `caretTextColor`, `selectedTextBackgroundColor`, `selectedTextForegroundColor`, then `installColors` with 16 `SwiftTerm.Color(red8:green8:blue8:)` values. All are public in SwiftTerm 1.21.0. `installColors` comes last, because it rebuilds the 256-colour table from the current background and text. It also survives `resetToInitialState`, which `hydrate` calls. The container and the pan view take the same background.

The controller applies the current palette in `init`. `TerminalScreen` applies it again when the theme changes. The session keeps running.

### D5. Five tabs; Terminals moves into Code

`AppTab` becomes `code`, `desk`, `conductor`, `runs`, `settings`. Five is the most an iPhone shows without a More tab.

`CodingTabView` gets the switcher `Chats | Terminals` and shows either the current chats content or `SessionInboxView`. Its rules:

- Terminals works when the server has no Coding Chat capability and while the summary loads. Only the Chats side is gated.
- **Open Terminals** in the "not on this server" state selects the Terminals side.
- Each side keeps its own toolbar button (new chat, new session). The title is `Code` for both.
- The unseen-chat badge stays on Code.

`CodingChatThreadView` hides the tab bar, as the board shows. `TerminalScreen` already does.

### D6. One `SegmentedSwitcher` primitive [planner-decided, H3]

New `App/SegmentedSwitcher.swift`: a generic control with the board's look. The track is `background` with a 1 pt border and radius 6. The active segment is `card` with semibold text. A segment is 30 pt high, inside a tap area of at least 44 pt. Each segment is a button with the selected accessibility trait.

It serves Code, Runs and the Settings mode. HARN-4903 can use it for effort. The native segmented `Picker` cannot take theme colours per instance. The terminal's Peek/Fit picker stays native because the board does not show it.

### D7. Settings tab content and pairing sheet

New `App/Settings/SettingsTabView.swift`. Sections follow the board's order, with the Capabilities section the ticket adds:

1. **Appearance:** mode switcher `Light | Dark | System`, then all 17 themes in one card. A row is a four-colour swatch (background, sidebar, foreground, primary), the name and a check.
2. **Server Connection:** connected state with host name, server version, chat engine, **Change server**, **Forget server** with its confirmation. When unpaired: "Not connected" and **Connect server**.
3. **Capabilities:** the four rows that exist today.
4. **Notifications & Refresh:** **Test Push Alert** with its result, Auto-refresh, Runs window and the polling note.

Sections 3 and 4 show only while paired, as today. Appearance always shows.

**Which row is checked** [planner-decided, H3]: the theme on screen has the check and the tinted row. In System mode the other slot's theme also has a check, without the tint. Without it, a tap on a dark theme during the day would show no effect. The board draws only one state, and it does not cover this case.

`PairingSettingsSheet.swift` moves to `App/Settings/ConnectionSheet.swift` and keeps only the pairing form. Title **Change Server**, **Cancel**, fields Server URL and Bearer token, primary button **Verify & Save**. It closes on success. The Keychain and verification logic does not change. `ServerGate`'s **Connect server** button opens the same sheet from any tab.

### D8. Fixture mode for screenshots: launch contract [planner-decided, H3]

A UI test target, `ConductorMobileUITests`, starts the app with launch arguments:

- `-ui-fixtures` starts the app with fixture data.
- `-theme.mode light -theme.light notion-light`, or `-theme.mode dark -theme.dark catppuccin-frappe`. `UserDefaults` reads launch arguments of this form before stored values, so no extra code is needed.

New `App/UIFixtures.swift`, all inside `#if DEBUG`: a `FixtureTransport` that answers by request path, and a factory that returns an `AppSession` with that transport and an `InMemoryCredentialStore`. Release and Sideload builds do not contain it. An unknown path answers 404, so a missing fixture shows on screen. Dates are relative to now. The server is `https://conductor.example.com` with a dummy token.

`AppSession` exposes its `store` and `transport`. The Code list, thread, Terminals, Desk and Conductor views pass them to their models, whose initialisers already accept them. No screen then reaches the network or the Keychain in fixture mode.

*Rejected:* a `simctl` script with fixed sleeps (it cannot wait for content or tap); a snapshot library (a new dependency and stored images); a local stub server (more moving parts, and `ServerURL` refuses `http://`).

### D9. CI screenshots

New steps in the existing `macos` job, after the Simulator build, so that they reuse its build products:

1. Pick an available `iPhone 16` with an iOS 18 runtime from `simctl list -j`, newest first. Fail with a clear message when none exists.
2. Run `xcodebuild test` for that device id with `TEST_RUNNER_SNAPSHOT_DIR` set. `xcodebuild` passes the variable to the tests as `SNAPSHOT_DIR`. The tests write named PNG files there.
3. Fail when an expected file is missing.
4. Upload the folder with `actions/upload-artifact@v4`, with `if: always()`, as `ios-simulator-screenshots`.

Two tests run, one per theme, with one app start each. Each captures: `code-chats`, `code-terminals`, `coding-thread`, `desk`, `conductor`, `runs`, `settings-appearance`, `settings-connection`. The file name is `<theme>-<screen>.png`. The ticket names three screens; the others cost only a tap and give the visual check its evidence. The dark test then taps Nord in Settings and captures `switched-nord-code-chats.png`, which proves a live theme change. That makes 17 files.

**Why a UI test is needed:** the behaviour is the wiring of tabs, theme and views in a running app, and the ticket asks for it. No core unit test can show it. It runs in pull-request CI because the ticket asks for that; no task runs it by hand.

The UI test signs with the local ad-hoc identity (`CODE_SIGN_IDENTITY=-`), so it needs no team.

### D10. Documents

`AGENTS.md` names the board, the web theme source, the `Theme` rule (no literal colours in views) and the UI test. `README.md` describes the new tabs, Settings and the screenshots. The board file is a byte-exact copy, so its "15 themes" text stays.

## Re-plan (2026-12-28)

Read at `conductor-ios` `origin/main @ ae17103` (unchanged since the first plan) and the work branch `feat/harn-4911-ios-themes @ 581ea71`.

**Why:** the epic lead asked for a new plan after coder attempt 1 of the fix-up round timed out. The lead asked to replan only the unfinished work and keep the completed work. The next coder run then finished the fix-up round.

**State of the work branch:**

- Tasks 1.1 to 5.1 are done and ticked on the branch. I checked the code for the late tasks: `.toolbar(.hidden, for: .tabBar)` in `App/Coding/CodingChatThreadView.swift:58` (2.3), the `open` state in `App/Conductor/ConductorChatsView.swift:151` and the `needs you · <reason>` text in `App/Terminals/SessionInboxView.swift:311-319` (3.5).
- CI run 52305129321 (head dd2da90) is the baseline: green, 17 screenshots.
- CI run 52379971493 (head b2a25a1) is green with 17 screenshots after the fix-up round. Head `581ea71` differs from `b2a25a1` only by one deleted line in `.github/workflows/ci.yml`, the temporary branch push trigger. CI has not run on `581ea71`, because no pull request is open and the trigger is gone.
- No pull request exists for the branch. Task 5.2 is open.

**Answers to the lead's request:**

| Lead asked | Answer in this plan |
|---|---|
| Inspect pushed fixes first; keep completed work and run 52305129321 | Done above. No task repeats an implementation task. |
| Check System appearance, Forget Server, connection errors, segmented control and theme picker against the board | Task 6.2: check each item in the code and the PR-head screenshots. Fix only a real mismatch. |
| Run focused tests | Task 6.1: the `ConductorCore` tests in Docker. The UI tests run in pull-request CI (D9). |
| Verify final Light/Dark screenshots and CI on the current head | Task 6.1 opens the pull request, so CI runs on its head. Task 5.2 reads that run. |
| Finish 5.2 and submit the pull request | Tasks 6.1 and 5.2. |

### D11. Open the pull request first, so CI runs on the real head [planner-decided, H3]

CI runs on `pull_request` (`.github/workflows/ci.yml:3-7` on the work branch). Opening the pull request from `feat/harn-4911-ios-themes` gives a run on the exact head. *Rejected:* adding the push trigger back (it puts a temporary edit in the branch again); reusing run 52379971493 as final proof (its head is not the pull request head, even with the same source files).

### D12. Keep the branch history [planner-decided, H3]

The temporary CI commits (50eb5f5, c2a8665, b70cff7, ed96afe, b2a25a1) stay in the history. The final tree is clean, and a squash merge removes them. *Rejected:* a rebase with a force push, which would throw away the commits that the green runs tested.

## Visual Delta

The approved reference is an interactive HTML board; it has no PNG files. I read its markup, styles and script. The final task renders it for a side-by-side check.

**Surfaces**

| Region | Today | Board |
|---|---|---|
| Navigation bar, tab bar, switcher strip | system dark | `sidebar` with a 1 pt `border` line |
| Canvas | 09090B | `background` |
| Rows, form rows, composer box | card / elevated | `card`, 1 pt `border`, radius 8 |
| Sheets | background | `popover`, rows on `card` |
| Chat composer bar | card | `sidebar`; box is `card` with radius 14 |
| User message | elevated, radius 8 | 16% primary over card, border 28% primary over border, corners 14/14/4/14 |
| Send button | primary icon | `primary` circle, `primaryForeground` arrow |
| Primary buttons | text in background colour | text in `primaryForeground` |

**Legacy to remove:** the gear button, the Terminals tab, the Settings sheet, `Theme.elevated`, forced dark, the native segmented control in Runs.

**Compact controls:** 30 pt segments, 7 pt status dots, 11 pt monospaced metadata scaled with Dynamic Type through the existing `caption` style.

**Board regions and owners**

| Region | Owner |
|---|---|
| Tab bar with badges, navigation titles, switchers | this change |
| Chats list, Terminals list | this change |
| Desk row with a leading warning dot | this change: add the dot |
| Conductor row with a trailing `open` state | this change: add the state from `ConductorChatRef.open` |
| Conductor row age (`5m`) | kept difference: the chat list model has no time field |
| Terminals row `needs you · y/n` | this change: prefix the question, y/n and reply reasons, as `permission` has today |
| Runs list | this change: colours only |
| Settings tab, Change Server sheet | this change |
| Thread: message bubble, composer surfaces, hidden tab bar | this change |
| Thread: Markdown, tool groups, status row, keyboard button | HARN-4902 |
| Thread: context ring, subtitle, model pill, queue; model, context and new-chat sheet layouts | HARN-4903 |

## Reuse

Searched `Theme.`, `segmented`, `preferredColorScheme`, `PreferenceStore`, `HTTPTransport`, `CredentialStore`, `MetricRow` and `fixture` in `App/` and `Packages/`.

| Found | Decision |
|---|---|
| `App/Theme.swift` | extended: same API, new source |
| `AppPreferences`, `PreferenceStore` | extended with three theme values |
| `InMemoryCredentialStore`, `HTTPTransport` | reused by fixture mode |
| `StubTransport` and `Fixtures` in the core tests | left: they replay a queue of answers and are test-only; the app needs answers by path |
| Segmented `Picker` in `RunsTabView` | replaced by `SegmentedSwitcher` |
| `MetricRow`, `InlineErrorLine`, `PushTestRow` | reused in Settings |
| `PairingSettingsSheet` | split into the Settings tab and `ConnectionSheet` |
| Web `state.ts`, `terminal-palette.ts` | rules ported to Swift; the packages are TypeScript and cannot be shared |

## Risks / Trade-offs

- **R1** The app compiles only in CI. -> Push early and use CI as the compiler. Run the core tests in Docker first.
- **R2** A row built in a lazy closure may miss a theme change. -> The Nord screenshot shows it. If a row stays old, read a `Theme` colour in the enclosing `body`.
- **R3** SwiftUI may rebuild tab items and drop the badge colour. -> The appearance proxy covers new items. Check the badge in the screenshots.
- **R4** The runner image may drop the iPhone 16 or iOS 18. -> The step fails with a clear message instead of skipping.
- **R5** The Simulator adds minutes to the job, and its limit is 40. -> Read the new duration in CI. Raise the limit only if a run passes 30 minutes.
- **R6** SwiftUI and SwiftTerm both export `Color`. -> Write `SwiftTerm.Color` in `TerminalHostView.swift`.
- **R7** About 38 files change, and the limit for one pull request is 40. -> Do not add clean-up edits. `RunRowView`, `RunsListView`, `ProjectsListView`, `ToolCallCard` and `MessageText` need no edit.
