## Why

`Config/Base.xcconfig` assigns `PRODUCT_BUNDLE_IDENTIFIER` from an expression that contains `PRODUCT_BUNDLE_IDENTIFIER`. Xcode 26.3 (17C529) and its `xcodebuild` crash with SIGSEGV when they expand it, so the project cannot be opened or built there. CI builds only with Xcode 16.4, so it did not catch the crash.

## What Changes

- Remove the self-referencing assignment from `Config/Base.xcconfig`. It keeps the neutral identifier and the optional include of `LocalSigning.xcconfig`.
- Add a release-type build configuration, `Sideload`, whose `Config/Sideload.xcconfig` sets the app's identifier from `CONDUCTOR_BUNDLE_ID`.
- `scripts/build-sideload.sh` builds `Sideload` when the environment gives a bundle identifier, and `Release` otherwise. Its command-line interface does not change.
- CI checks all three identifier paths, and resolves the settings with Xcode 26.3 as well as 16.4.
- The README and `Config/LocalSigning.xcconfig.example` describe the same precedence.

Existing `Config/LocalSigning.xcconfig` files keep working without an edit.

## Impact

- Files: `Config/Base.xcconfig`, `Config/Sideload.xcconfig` (new), `Config/LocalSigning.xcconfig.example`, `project.yml`, `scripts/build-sideload.sh`, `.github/workflows/ci.yml`, `README.md`.
- No Swift code, API or dependency changes.
- A direct `xcodebuild -configuration Release CONDUCTOR_BUNDLE_ID=…` no longer changes the identifier. Only the script documented that setting; a direct caller must use `-configuration Sideload`.
