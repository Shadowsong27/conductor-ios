## Context

Evidence is from `origin/main` @ `0fae732`.

- `Config/Base.xcconfig:1` sets `com.example.conductormobile`, line 4 includes `LocalSigning.xcconfig`, and line 8 is `PRODUCT_BUNDLE_IDENTIFIER = $(CONDUCTOR_BUNDLE_ID:default=$(PRODUCT_BUNDLE_IDENTIFIER))`. Line 8 is the recursion. It came from D12 of `specs/changes/scaffold-ios-foundation/design.md`.
- `project.yml:26-29` uses that file for the app target's `Debug` and `Release` configurations.
- `scripts/build-sideload.sh:46-53` takes `PRODUCT_BUNDLE_IDENTIFIER` from the environment, unsets it, and passes it as `CONDUCTOR_BUNDLE_ID` (lines 129-131). A `PRODUCT_BUNDLE_IDENTIFIER` on the command line would also change package targets such as `SwiftTerm_SwiftTerm.bundle`.
- `.github/workflows/ci.yml` pins Xcode 16.4. The `macos-15` image also has `/Applications/Xcode_26.3.app`, build 17C529 (runner-images `macos-15-Readme.md`, image 20261215). That is the build named in the ticket.

An xcconfig evaluates lazily. No later line can save the value that `LocalSigning.xcconfig` gave `PRODUCT_BUNDLE_IDENTIFIER` and also reassign that setting without a self-reference. So the choice between the local value and the script value must be made outside `Base.xcconfig`.

The planning host has no Xcode. The crash and the fix were not run during planning; CI supplies that proof (D3).

## Goals / Non-Goals

**Goals:**
- No setting refers to itself, directly or through another setting.
- Precedence stays: script environment value, then `LocalSigning.xcconfig`, then `com.example.conductormobile`.
- Package resource bundles keep their own identifiers.

**Non-Goals:**
- Moving the full CI build to Xcode 26, or changing the README's Xcode requirement.
- Changing team resolution, signing or export.
- Editing the finished `scaffold-ios-foundation` change. D1 here replaces the assignment described in its D12.

## Decisions

### D1 [planner-decided, H3] Select the override with a `Sideload` build configuration

`Config/Base.xcconfig` keeps the neutral identifier, the version settings and the optional include. Line 8 and its comment go away.

`Config/Sideload.xcconfig` is new:

```xcconfig
#include "Base.xcconfig"
CONDUCTOR_BUNDLE_ID = com.example.conductormobile
PRODUCT_BUNDLE_IDENTIFIER = $(CONDUCTOR_BUNDLE_ID)
```

A command-line `CONDUCTOR_BUNDLE_ID` overrides the neutral default in that file. The assignment comes after the include, so it also wins over `LocalSigning.xcconfig`. The team still comes from the local file or the command line.

`project.yml` gains `Sideload: release` under `configs` and `Sideload: Config/Sideload.xcconfig` under the target's `configFiles`. XcodeGen documents custom configurations of type `release` (ProjectSpec, "Configs"). `Debug` stays the default configuration, because XcodeGen picks the first name alphabetically. The scheme does not change.

| Path | Configuration | Identifier |
|---|---|---|
| Default build | Debug or Release | `com.example.conductormobile` |
| Local signing file | Debug or Release | value in `LocalSigning.xcconfig` |
| Script with environment value | Sideload | `CONDUCTOR_BUNDLE_ID` |

Rejected:
- **Rename the setting in `LocalSigning.xcconfig`** (for example, set `CONDUCTOR_BUNDLE_ID` there). It is smaller, but an existing local file would be ignored or would beat the script. The ticket keeps `PRODUCT_BUNDLE_IDENTIFIER` in that file.
- **Replace the inner reference with `$(inherited)`.** It still resolves the same setting inside its own `default=` expression, and nothing shows that Xcode 26.3 handles it.
- **Pass `PRODUCT_BUNDLE_IDENTIFIER` on the command line, or use `-xcconfig`.** Both apply to every target, including Swift packages.
- **Write a temporary override xcconfig from the script.** A killed script would leave a file that silently changes later Xcode builds.

### D2 [planner-decided, H3] The script picks the configuration

The script sets `CONFIGURATION_NAME=Release`, or `Sideload` when `BUNDLE_ID_INPUT` is non-empty. It uses that name for `-configuration` and for the unsigned product path (`Build/Products/<name>-iphoneos/`), which is hard-coded to `Release-iphoneos` today. The archive path does not depend on the configuration. Do not export a variable called `CONFIGURATION`, because `xcodebuild` imports the environment as build settings.

The environment variables, `.ipa` names and messages stay the same.

### D3 [planner-decided, H3] CI proves the paths on both Xcode versions

Two steps in the existing macOS job, with no new script file:

1. **Resolve settings.** Run `xcodebuild -showBuildSettings -json` for each table row in D1, once with Xcode 16.4 and once with `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer`. Read the `ConductorMobile` target's `PRODUCT_BUNDLE_IDENTIFIER` and compare it. The local-file and script rows use a temporary `Config/LocalSigning.xcconfig` with a neutral test identifier. This is cheap and needs no Metal toolchain.
2. **Build the override.** With the same temporary file present, run the script with `PRODUCT_BUNDLE_IDENTIFIER=com.example.override`. Read `CFBundleIdentifier` from the built app and from its `SwiftTerm_SwiftTerm.bundle`. The app must match and the bundle must not. Remove the temporary file on exit.

The existing unsigned sideload step stays and covers the script's `Release` path. No Swift unit test can observe build settings, so none is planned.

Rejected: a full Xcode 26.3 build in CI. SwiftTerm can need a separate Metal toolchain download there (README, "Notes"), and the crash is in settings expansion.

## Reuse

Search terms: `BUNDLE_ID`, `BUNDLE_IDENTIFIER`, `xcconfig`, `bundleIdentifier`, across `origin/main`.

- `Config/Base.xcconfig`: edited, and included by the new file so version settings are not copied.
- `BUNDLE_ID_INPUT` handling in `scripts/build-sideload.sh`: kept; only the configuration choice is added.
- `.github/workflows/ci.yml` macOS job: extended; no second job.
- No other code reads the identifier.

## Risks / Trade-offs

- **R1** Settings resolution might not reproduce the crash seen in the IDE or in a full build -> run the new check against the old `Base.xcconfig` first and record the result in the PR. If it does not crash, say so; do not claim a reproduction.
- **R2** Xcode maps a custom configuration to a package build type by its own rules -> the override build in CI proves that packages build and link under `Sideload`.
- **R3** A later runner image may drop Xcode 26.3 -> the step then fails with a missing path; update the path to an available Xcode 26 or later. Do not skip silently.
- **R4** The override build adds a second device build to CI -> the whole job takes about 2 minutes today and its limit is 40.
