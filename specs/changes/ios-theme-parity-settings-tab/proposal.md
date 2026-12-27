# Proposal: ios-theme-parity-settings-tab

Ticket: HARN-4911 (iOS themes, Settings tab, 5-tab navigation, Simulator screenshots in CI)

## Why

The iOS app has one hardcoded dark palette and opens Settings from a gear on every tab. Conductor Web has 17 themes with System, Light and Dark modes. The approved board gives the phone the same themes, a Settings tab and five tabs. No reviewer can see the app today, because CI builds it but never renders it.

## What Changes

- Add Conductor Web's 17 themes (6 light, 11 dark) and a System / Light / Dark mode. The default is System, with `notion-light` and `catppuccin-frappe`. The choice is stored on the device.
- Apply the semantic surfaces of the board to every screen, and remove the forced dark appearance.
- Give the native terminal the background, text, cursor, selection and 16 ANSI colours of the active theme.
- Change the tabs to Code (Chats | Terminals), Desk, Conductor, Runs (Runs | Projects) and Settings. The Terminals tab moves into Code. The gear button goes away.
- Add a Settings tab: Appearance, Server Connection, Capabilities, Notifications & Refresh. Pairing becomes a **Change Server** sheet.
- Add a Simulator UI test with fixture data. CI uploads named screenshots in `notion-light` and `catppuccin-frappe` on every pull request.
- Copy the approved board to `docs/design/ios-ux-overhaul.html`, and point `AGENTS.md` at the board and the web theme source.

## Impact

- **Code:** `App/`, `Packages/ConductorCore/` (new `Theme/` folder and `AppPreferences`), a new `UITests/` target, `project.yml` and `.github/workflows/ci.yml`.
- **APIs and dependencies:** none change. SwiftTerm stays at 1.21.0.
- **Users:** a phone in Light appearance shows the app in Notion Light after the update. Terminals is one tap further away, inside Code.
- **CI:** the `macos-15` job gets longer, because it boots a Simulator and runs two UI tests.
- **Next tickets:** HARN-4902 (chat reading) and HARN-4903 (chat controls) extend the themes, the segmented switcher, the fixtures and the UI tests added here.
