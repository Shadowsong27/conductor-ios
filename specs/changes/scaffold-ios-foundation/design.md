## Context

Evidence: `conductor-ios` `origin/main` @ `ba65b03`; `agentic-conductor` `origin/main` @ `2d77fdaa` (also the deployed build). `AGENTS.md` and `V1_SPEC.md` bind this plan. The repo has no code yet, so there is no local pattern to copy.

**UI board.** Attempt 1 stopped because no UI board was approved. The live policy of epic HARN-4692 (native iOS app) now says `ui_design_board: waived`. The `item_updated` event at 2026-12-25T15:14:26Z on the epic records the change. The daemon did not add its policy section to this run's context, so this plan read the epic event directly. The layout decisions below are therefore made here.

**Backend facts the client depends on**

| Route | Answer | Source in `agentic-conductor` |
|---|---|---|
| `GET /api/v1/auth/status` | `{auth_required, authenticated}`. Always 200. A wrong token and a lockout both give `authenticated: false` | `server/auth.py` |
| `GET /api/v1/mobile/summary` | `V1_SPEC.md` shape. `chat_engine_name`, `epic_key`, `project_key`, `oldest_filed_at` and project `key` can be null | `server/mobile.py` |
| `GET /api/v1/terminals` | `{terminals: [...], repo_usage, ssh_user, ssh_host}` | `server/terminals.py` |
| `GET /api/v1/terminals/external` | `{sessions: [...]}`. A row has `name` and `windows`; it has no `id`, `label` or `status` | `hosts/terminal_models.py` |
| `POST /api/v1/terminals` | 201 with one record. Unknown request keys are refused | `server/terminals.py` |
| `DELETE /api/v1/terminals/{id}` | `{stopped: true}` | `hostd/terminals.py` |
| `POST /api/v1/notifications/test` | `{sent, kind}`; needs both actor headers | `server/notifications.py` |

Error bodies come in four shapes: `{detail: {code, message}}` (auth), `{detail: {code, reason}}` (terminals), `{detail: [{msg, ...}]}` (FastAPI validation), and top-level `{code, error?}` (notifications). A lockout is 429 with `Retry-After`.

Timestamps are RFC 3339 with `Z` or `+00:00`, and with zero to six fraction digits.

**Build hosts.** The eligible hosts are Linux and have no Swift toolchain. A throwaway package was built and tested in Docker `swift:6.1` on 2026-12-25. It proved: tools version 6.0 with these platforms; `URLSession.data(for:)`; a session delegate that refuses redirects; and `ISO8601DateFormatter` parsing for all five timestamp forms, when tried first without and then with fractional seconds. The app target compiles only in CI.

## Goals / Non-Goals

**Goals:** a tested core package, an app that pairs with a server and shows live counts, green macOS CI, and a one-command sideload build.

**Non-Goals:** WebSocket client, terminal view, session list and New Session sheet (HARN-4700); Desk, Chat and Runs content; the button for a test notification (Wave 4b; only the client method lands here); several server profiles; app icon; edits to `V1_SPEC.md`.

## Decisions

**D1 [planner-decided, H3] SwiftTerm is pinned to exact `1.21.0`, and CI selects Xcode 16.4.**
- The `macos-15` image has Xcode 16.0 to 16.4 and 26.0.1 to 26.3; 16.4 is the default (runner-images readme, image `20261215.0925.1`). Xcode 16.4 ships Swift 6.1.
- `v1.21.0` declares tools version 6.0. The `v1.99.x` tags declare 6.2, which Xcode 16.4 cannot read. SwiftTerm's own workflow at `v1.21.0` builds on `macos-15` with Xcode 16.4.
- Set `DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer`, so a new image default cannot change the build.
- Rejected: `v1.99.6` on Xcode 26, because its numbering suggests a preview of 2.0, and Xcode 26 installs the Metal compiler separately. Rejected: `from: 1.21.0`, because it would resolve to `1.99.x`.

**D2 [planner-decided, H3] `xcodebuild` gets `-skipPackagePluginValidation`.** SwiftTerm `1.21.0` runs a build tool plugin (`SwiftTermBuildInfoPlugin`). Headless `xcodebuild` refuses a plugin that nobody has approved. This adds one flag to the ticket's command. The exact version pin limits what the flag trusts.

**D3 [planner-decided, H3] Package layout.** Tools version 6.0, Swift 6 language mode, no dependencies, all public types `Sendable`. Files that use networking import `FoundationNetworking` behind `#if canImport`.

```text
Packages/ConductorCore/
  Package.swift
  Sources/ConductorCore/
    Models/      AuthStatus, MobileSummary, SessionEnums, TerminalModels, TerminalControlFrame
    Networking/  ConductorJSON, HTTPTransport, ConductorAPIClient, ConductorAPIError
    Pairing/     ServerURL, CredentialStore, PairingVerifier
    Inbox/       SessionInboxSorter
  Tests/ConductorCoreTests/
```

The app uses Swift 5 language mode, because SwiftTerm's UIKit types are not annotated for Swift 6. Tests use XCTest.

**D4 [planner-decided, H3] Strict on shape, tolerant of growth.** This applies the `AGENTS.md` rule "strict decoding with forward-compatible defaults".
- A missing required key or a wrong type throws. Unknown keys are ignored.
- Optional keys: `agent_state`, `pane_command`, `last_activity_at`, `attention_reason`. A missing `external` is `false`. A missing capability is `false`.
- `AgentState`: null, missing or unrecognised becomes `.unknown`.
- `TerminalPreset`, `SessionStatus`, `AttentionReason` and `ClosedReason` have an `.unrecognized(String)` case that keeps the raw value. `TerminalPreset.creatable` lists the five real presets.
- `TerminalCreateRequest` omits nil keys and uses the snake_case names in `V1_SPEC.md`.
- Rejected: plain raw-value enums, because one new preset on the server would break the whole list.

**D5 [planner-decided, H3] `TerminalControlFrame` is one enum with associated values.** It encodes exactly the documented keys, because the server refuses extras. An unknown `type` throws a typed error, and the caller decides whether to ignore it.

**D6 [planner-decided, H3] The client sits on a small `HTTPTransport` protocol.** Tests pass a stub transport. The real one wraps an ephemeral `URLSession` with cookies off, a 15 s request timeout and redirects refused. Refusing redirects keeps the token on the paired host. Rejected: a `URLProtocol` stub, because it depends on global state and behaves differently on Linux.
- Every request carries `X-Actor-Kind: human` and `X-Actor-Id: ios-operator`. `Authorization` is sent only when the token is not empty.
- A path parameter is percent-encoded as one segment.

**D7 [planner-decided, H3] One error type, `ConductorAPIError`.**

| Case | When |
|---|---|
| `unauthorized` | 401 |
| `rateLimited(retryAfter:)` | 429 |
| `server(status:code:message:)` | any other 4xx or 5xx, read from the four body shapes |
| `unexpectedResponse(status:)` | a 3xx, or a 2xx body that is not JSON |
| `decoding(String)` | JSON that does not match the model; names the key path, never the body |
| `transport(URLError.Code)` | the request did not complete |

`CancellationError` and `URLError.cancelled` surface as `CancellationError`. No case holds the token.

**D8 [planner-decided, H3] HTTPS only.** `V1_SPEC.md` locks the transport to HTTPS on port 443. `ServerURL` trims the text, adds `https://` when there is no scheme, and keeps only scheme, host and port. It refuses `http://`, embedded user info and an empty host. The app adds no App Transport Security exception. As a result `http://192.168.88.6:8787` cannot be paired; the operator uses the HTTPS address.

**D9 [planner-decided, H3] Pairing order.** `PairingVerifier` calls `auth/status`, then `mobile/summary`.
- `auth_required` true and `authenticated` false gives `tokenRejected`. It does not call the summary, because a second failed call counts towards the server's lockout.
- Credentials are saved only after both calls pass.
- An empty token is valid when the server does not require auth.
- With a blank token field, the stored token is reused only when the server origin is unchanged. A changed origin never receives the old token.

**D10 [planner-decided, H3] Credential storage.** `CredentialStore` has `load`, `save` and `clear` for one `ServerCredentials` value (URL and token). The core ships `InMemoryCredentialStore`. The app ships `KeychainCredentialStore`: one generic password item, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, no access group (a free Apple ID needs none). `save` updates an existing item. `description` and `debugDescription` of the credentials hide the token.

**D11 [planner-decided, H3] Inbox order.** `InboxSession` wraps a Conductor or an external session. Its id is prefixed `conductor:` or `external:`. Rank: `needs_you`, `working`, `idle`, `shell`, `unknown`, exited. An exited session ranks last whatever its agent state. Ties go to the newest `last_activity_at` (else `created_at`), then to the id, so the order is stable between refreshes.

**D12 [planner-decided, H3] Signing.** Tracked `Config/Base.xcconfig` sets a neutral bundle id (`com.example.conductormobile`), includes the gitignored `LocalSigning.xcconfig` with `#include? "LocalSigning.xcconfig"`, and then reassigns `PRODUCT_BUNDLE_IDENTIFIER = $(CONDUCTOR_BUNDLE_ID:default=$(PRODUCT_BUNDLE_IDENTIFIER))`, so the script's environment bundle id wins over the local file and the local or neutral value remains when unset. The target reads it through `configFiles`. `project.yml` must not set the bundle id or team, because target settings override an xcconfig. `scripts/build-sideload.sh` reads `DEVELOPMENT_TEAM` from the environment, or from `Config/LocalSigning.xcconfig` when the environment variable is empty, and passes it to `xcodebuild` as `DEVELOPMENT_TEAM`; it captures the environment's `PRODUCT_BUNDLE_IDENTIFIER` and passes it as the `CONDUCTOR_BUNDLE_ID` build setting.

**D13 [planner-decided, H3] CI also runs the sideload script in unsigned mode.** No build host has Xcode, so this is the only proof that the script works before merge. It costs a few more macOS minutes per run. One job holds all steps, so the machine starts once.

**D14 [planner-decided, board waived] Theme tokens.** Values are the hex form of the Console's zinc `.dark` block (`frontend/src/index.css`). The app is dark only.

| Token | Hex | Use |
|---|---|---|
| `background` | `#09090B` | screen |
| `card` | `#18181B` | rows and panels |
| `elevated` | `#27272A` | sheets' inner controls and pills |
| `border` | white at 10% | 1 pt hairlines |
| `foreground` | `#FAFAFA` | text |
| `mutedForeground` | `#9F9FA9` | secondary text and healthy zeroes |
| `primary` | `#E4E4E7` | tint and main button |
| `needsYou` | `#E9B949` | waiting on the operator, count above 0 only |
| `success` | `#4DAB9A` | connected |
| `destructive` | `#FF6467` | errors, Forget server |

The Console uses one value for card and popover. The UI Design Guide forbids that, so `elevated` takes the Console's `secondary` value. Radii are 8 for panels and 6 for controls. No thick coloured edges.

**D15 [planner-decided, board waived] Shell.** A `TabView` with one `NavigationStack` per tab. Each has its title and a gear button that opens the settings sheet.

| Tab | SF Symbol | Paired content in this ticket |
|---|---|---|
| Terminals | `terminal` | Running, Needs you, Working |
| Desk | `tray.full` | Waiting decisions |
| Conductor | `bubble.left.and.bubble.right` | Chat engine name; Connected or Offline |
| Runs | `play.circle` | Running runs |

- Unpaired: `ContentUnavailableView` titled "No server connected" with a "Connect server" button.
- Paired: rows of label and monospaced count, then one muted line saying the full view is not in this build. Zero is muted; Needs you above 0 is amber.
- The summary loads on launch, on return to the foreground and on pull to refresh. No timer.
- On a failed refresh the last counts stay, with one inline error line and no alert.

**D16 [planner-decided, board waived] Pairing and settings sheet.** A native `Form` with a Server URL field, a secure Token field and a Connect button.

| State | What shows |
|---|---|
| Empty | Connect is disabled until the URL is not empty |
| Verifying | Fields disabled, progress view in the button row; closing the sheet cancels |
| Connected | Green dot, server version, chat engine name, "Forget server" with a confirmation |
| Token rejected | "Token rejected. Check the token. After several failures the server blocks attempts for a while." |
| Unreachable | "Cannot reach this server. Check the address and your connection." |
| Not a Conductor server | "This address did not answer like a Conductor server." |
| Bad URL | "Enter an https:// address." |

Rate limits, other server errors and Keychain failures show their own message in the same row. The stored token is never shown; its field reads "Saved" as placeholder. A failed check leaves the old credentials in place.

## Visual Delta

There is no legacy screen to replace and no board image to compare. Surfaces follow D14: `background` for the screen, `card` for rows, `elevated` for controls inside a sheet. Controls are native SwiftUI at system sizes, with touch targets of at least 44 pt.

The repo has no render recipe and the build hosts cannot run a simulator. The last phase therefore checks the views against D14 to D16 by reading the code, and the pull request says that no render was made.

## Reuse

None found in this repo: `git ls-tree -r origin/main` lists only `AGENTS.md`, `README.md` and `V1_SPEC.md`. The wire contract is re-declared in Swift because the backend has no Swift client. Among other local repos, only `hexline` has an iOS app; it uses Capacitor with a committed `.xcodeproj`, which `AGENTS.md` forbids here.

## Tests

Unit tests only. No integration test is needed. Fixtures copy the backend field names and use invented values; no real session data goes into the repo.

Linux command, which leaves no root-owned files in the checkout:

```text
docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
```

## Risks / Trade-offs

- **R1** App code compiles only in CI -> push early and read the CI log; keep logic in the core package, which runs on Linux.
- **R2** A private repo pays for macOS minutes, and this repo has never run Actions -> one job, cancel superseded runs, 40 minute limit. If the job never starts, report it as a billing or permission problem rather than changing the runner.
- **R3** Xcode 26 on the operator's Mac may lack the Metal compiler that SwiftTerm needs -> the README names `xcodebuild -downloadComponent MetalToolchain`.
- **R4** Keychain items can outlive an app uninstall -> "Forget server" removes them, and the README says so.
- **R5** Keychain behaviour and the look of the screens have no automated proof here -> the operator checks them at the first sideload.
