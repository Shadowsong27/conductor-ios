# Proposal: ios26-compat-themed-segmented-controls

## Why

The operator built `conductor-ios` with Xcode 26.3 and ran it on an iOS 26 iPhone (HARN-4998).
Two things looked wrong. Liquid Glass bar chrome clashes with our 17-theme bar appearance. The
two raw `.pickerStyle(.segmented)` controls still show an unthemed system pill. The operator
locked option O1: opt out of Liquid Glass with `UIDesignRequiresCompatibility: true`.

## What Changes

- `project.yml`: add `UIDesignRequiresCompatibility: true` to the `ConductorMobile` info
  properties. iOS 26 then draws the classic flat tab bar, navigation bar and toolbar.
- CI (`macos` job): after `xcodegen generate`, assert that the generated `App/Info.plist`
  holds `UIDesignRequiresCompatibility = true`.
- `App/SegmentedSwitcher.swift`: add a `compact` size for toolbars and a `horizontalInset`
  parameter. Defaults keep every current call site unchanged.
- `App/Terminals/TerminalScreen.swift`: replace the raw Peek/Fit `Picker` with a compact
  `SegmentedSwitcher`. Keep the accessibility label `Terminal mode` and the `.peek` / `.fit`
  behaviour.
- `App/Coding/ModelEffortSheet.swift`: replace the raw Effort `Picker` with `SegmentedSwitcher`
  with zero outer inset, so it lines up with the model cards.
- Screenshot UI test: add a `terminal-screen` capture (Light + Dark), so CI shows the themed
  Peek/Fit toggle beside `SourceBadge` and the `⋯` menu. The PNG count goes from 29 to 31
  (CI list and `AGENTS.md` updated).

## Impact

- Code: `project.yml`, `.github/workflows/ci.yml`, `App/SegmentedSwitcher.swift`,
  `App/Terminals/TerminalScreen.swift`, `App/Coding/ModelEffortSheet.swift`,
  `UITests/ScreenshotTests.swift`, `AGENTS.md`.
- No `ConductorCore`, API or data change. No new dependency.
- Xcode 16.4 (the CI toolchain) ignores the new Info.plist key; Xcode 26 builds honour it.
