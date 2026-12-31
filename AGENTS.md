# AGENTS.md — conductor-ios

`conductor-ios` is the native SwiftUI + SwiftTerm iOS operator app for **Agentic Conductor** (`Shadowsong27/agentic-conductor`), designed for sideloading via Xcode or SideStore (free Apple ID compatible, zero paid APNs requirement) and seamless Desktop SSH <-> Mobile terminal unification over Conductor's `tmux` backend.

## Architecture & Module Boundaries

- **Pure Swift Core Package (`Packages/ConductorCore/`):**
  - All API models (`Codable`, strict decoding with forward-compatible defaults), HTTP/REST client (`URLSession`), Keychain/token credential interface, WebSocket terminal frame codec (binary PTY bytes + JSON control frames: `resize`, `claim`, `mode`, `ping`, `pong`, `meta`, `ready`, `closed`, `error`), foreground-resume reconnect state machine, and view-model/inbox sorting logic live here.
  - Zero UIKit/SwiftUI dependency inside `ConductorCore` so unit tests run cleanly via `swift test` on both macOS and Linux CI.
- **Native iOS App (`App/`):**
  - SwiftUI (iOS 17+) using **SwiftTerm** (`https://github.com/migueldeicaza/SwiftTerm`) for native Metal/CoreText terminal rendering.
  - **XcodeGen (`project.yml`)** is the single source of truth for the Xcode project. **Never commit `.xcodeproj`** to git; generate it via `xcodegen generate` in CI and local sideload scripts.
  - Follow native iOS HIG and Conductor Web's themed visual language: every surface and accent comes from the active theme's semantic tokens (see the theme source below), with muted healthy zeroes, `needs_you` amber/warning highlight, and crisp monospaced metadata.
  - **Theme source:** the 17 themes and their colour tokens follow Conductor Web: `frontend/src/lib/theme-config.ts` and `frontend/src/index.css` (plus `docs/design/console-v2/_shell.css`) in `Shadowsong27/agentic-conductor`. `ConductorCore/Theme/` holds the catalogue, the selection rules and the terminal palette; `App/Theme.swift` exposes the tokens. Views read `Theme.*` tokens and never use literal colours.
  - **Approved visual boards:** `docs/design/ios-ux-overhaul.html`, `docs/design/ios-discovery-and-resume.html`, `docs/design/ios-epic-chat.html` and `docs/design/ios-chat-polish-preview.html` and `docs/design/ios-roadmap-and-decision-badge-preview.html` (copies of the boards from the approved board branches with sample hostnames/URLs neutralized). Check new screens against them.
  - **Screenshot UI test:** `UITests/ScreenshotTests.swift` starts the app with `-ui-fixtures` (fixture data in `App/UIFixtures.swift`, debug builds only) and writes 61 named PNG files. The `ui-evidence` CI job runs the screenshot test and uploads the `ios-simulator-screenshots` artifact on every pull request,
  and its check is green only when the UI tests passed and all 61 PNG files were written and uploaded.
- **Testing & CI:**
  - Every PR runs unit tests on `ConductorCore` (`swift test`) AND an unsigned iOS Simulator build (`xcodegen generate && xcodebuild build -scheme ConductorMobile -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`) on GitHub Actions `macos-15`.
  - Never hardcode server URLs, bearer tokens, Apple Team IDs, or personal bundle identifiers in tracked files; read signing overrides from local gitignored `Config/LocalSigning.xcconfig` or env vars (`DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER`).
- **Conventions:** Conventional Commits; small, focused PRs; no force-unwraps (`!`) in networking/WebSocket code.
