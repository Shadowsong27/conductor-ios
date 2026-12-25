# conductor-ios

Native SwiftUI + SwiftTerm iOS operator app for Agentic Conductor.

The repository contains:

- `Packages/ConductorCore/` — pure Swift package with the REST client, wire models, terminal control frames, Session Inbox sorter, credential store protocol and pairing verifier. It has no UIKit, SwiftUI or Security dependency.
- `App/` — the SwiftUI app shell (`ConductorMobile`): dark/zinc theme, four tabs (`Terminals`, `Desk`, `Conductor`, `Runs`) and the Server Pairing & Settings sheet.
- `project.yml` — the XcodeGen source of truth for `ConductorMobile.xcodeproj`. Never commit the generated `.xcodeproj`.
- `Config/Base.xcconfig` — neutral bundle identifier; `Config/LocalSigning.xcconfig` (gitignored) holds personal signing values.
- `.github/workflows/ci.yml` — macOS CI for package tests, the unsigned simulator build and the sideload build.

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

Pair with the server's `https://` address and a Bearer token in the Server Pairing sheet (gear button on every tab). `http://` addresses are refused; use the HTTPS address published by the Conductor deployment. Pairing checks `GET /api/v1/auth/status` and then `GET /api/v1/mobile/summary`, and saves the URL and token in the Keychain only after both checks pass. The stored token is never displayed.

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

`Config/LocalSigning.xcconfig` is gitignored. The same values can also be passed as environment variables: `DEVELOPMENT_TEAM` wins over the file's team, and `PRODUCT_BUNDLE_IDENTIFIER` wins over the file's bundle identifier for the app target only. The sideload script passes the bundle identifier as `CONDUCTOR_BUNDLE_ID` so Swift package resource bundles keep their own identifiers.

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

## Notes

- Xcode 26 may not have the Metal toolchain that SwiftTerm needs. If the build asks for it, run `xcodebuild -downloadComponent MetalToolchain`.
- Keychain items can survive an app uninstall. If a previous pairing remains after deleting the app, open Server Pairing and use **Forget server** to remove it.
