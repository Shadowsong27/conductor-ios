## Why

`conductor-ios` holds only documents today. The terminal and Session Inbox work (HARN-4700) and the later Desk, Chat and Runs waves all need a shared Swift package, an app shell, stored credentials and CI before they can start.

## What Changes

- Add the pure Swift package `Packages/ConductorCore`: wire models, terminal control frames, REST client, server URL rules, credential store protocol, pairing check and Session Inbox sorting.
- Add the XcodeGen project (`project.yml`) and the SwiftUI app: four tabs, dark zinc theme, and a sheet that pairs with a server and stores the credentials in the Keychain.
- Add macOS CI: package tests, an unsigned simulator build, and one run of the sideload script.
- Add `scripts/build-sideload.sh`: one command for an unsigned `.ipa` or a personal-team build.
- Pin SwiftTerm to release `1.21.0` and CI to Xcode 16.4.

## Impact

- New files only, except `README.md`. No backend change and no second repository.
- New third-party dependency: SwiftTerm `1.21.0`. The app links it; the core package does not.
- HARN-4700 (terminal view and Session Inbox) builds on these types and already waits for this ticket.
- CI uses GitHub-hosted `macos-15` minutes, on a private repository.
