# Design: ios26-compat-themed-segmented-controls

## Context

Facts at `origin/main @ 27ad9a5`:

- `project.yml:40-53` holds `targets.ConductorMobile.info` (`path: App/Info.plist`,
  `properties:`). `App/Info.plist` is generated and gitignored (`.gitignore` line 7).
- `.github/workflows/ci.yml:70-71` runs `xcodegen generate` in the `macos` job. The job already
  reads plist values with `/usr/libexec/PlistBuddy` (`ci.yml:182-183`). The `ui-evidence` job
  (`ci.yml:200-285`) lists the screenshot names it requires and prints `of 29`.
- `App/SegmentedSwitcher.swift` is the themed control: a 34 pt `Theme.background` track with a
  1 pt `Theme.border` stroke, 30 pt segments, the active one on `Theme.card`, text
  `Theme.foreground` / `Theme.mutedForeground`, a 44 pt tap area, and an outer
  `.padding(.horizontal, 16)` plus `.padding(.vertical, 3)`. It is used in `CodingTabView`,
  `NewCodingChatSheet`, `RunsTabView` and `SettingsTabView`.
- `App/Terminals/TerminalScreen.swift:186-201`: the `.topBarTrailing` group holds
  `SourceBadge`, a raw `Picker("Mode")` with `.pickerStyle(.segmented)`, `.frame(width: 116)`,
  `.accessibilityLabel("Terminal mode")`, then the `ellipsis.circle` menu.
  `TerminalMode` (`ConductorCore/Terminal/TerminalTarget.swift:12`) has `.peek` and `.fit`;
  the binding is `model.mode` / `model.setMode(_:)`.
- `App/Coding/ModelEffortSheet.swift:52-59`: a raw `Picker("Effort")` with
  `.pickerStyle(.segmented)` inside a `VStack` that already has the sheet's 14 pt horizontal
  padding.
- `UITests/ScreenshotTests.swift` captures `coding-model-sheet` already. No capture shows the
  terminal screen. The Terminals list fixture has a `Build shell` row (`App/UIFixtures.swift:324`).
- Eligible build hosts are Linux. Only CI on `macos-15` can
  build and render the app.

## Goals / Non-Goals

**Goals**
- iOS 26 builds use classic, non-glass bar chrome.
- CI fails if the generated Info.plist lacks the key.
- No raw segmented picker remains in the app.
- CI screenshots show the themed Effort switcher and the themed Peek/Fit toggle in Light
  (`notion-light`) and Dark (`catppuccin-frappe`).

**Non-Goals**
- No change to `ThemeStore.applyBarAppearance()`. The opt-out keeps its UIKit appearance in
  effect; the screenshots confirm the tab bar is unchanged.
- No Xcode 26 runner in CI. CI stays on Xcode 16.4, which ignores the key.
- No terminal WebSocket fixture.

## Decisions

### D1. Opt out with `UIDesignRequiresCompatibility: true` (operator-locked, O1)

Add the key under `targets.ConductorMobile.info.properties` in `project.yml`. XcodeGen writes
it as `<key>UIDesignRequiresCompatibility</key><true/>`. Rejected: adopting Liquid Glass. The
operator chose O1 in HARN-4998.

### D2 [planner-decided, H3] Assert the key with PlistBuddy in the `macos` job

Add a step right after `Generate Xcode project` in the `macos` job:

```
VALUE=$(/usr/libexec/PlistBuddy -c 'Print :UIDesignRequiresCompatibility' App/Info.plist)
[ "$VALUE" = "true" ] || { echo "::error::App/Info.plist: UIDesignRequiresCompatibility is '$VALUE', expected true" >&2; exit 1; }
```

PlistBuddy prints `true` for a `<true/>` value and fails when the key is missing. It follows
the existing pattern at `ci.yml:182-183`. Rejected: a grep over `project.yml` (it does not prove
that XcodeGen wrote the key); a Swift unit test (the plist is not in `ConductorCore`); checking
the built `.app` (the build step comes later and the generated file is what the ticket names).

### D3 [planner-decided, H3] Extend `SegmentedSwitcher` with a size and an inset

The ticket asks for `SegmentedSwitcher` in the sheet and a "SegmentedSwitcher-style" toggle in
the toolbar. Both need a change to the switcher's outer padding, and the toolbar needs a smaller
size. Add two parameters with defaults that keep the current look:

- `size: SegmentedSwitcher.Size = .regular`, an enum with `regular` and `compact`.
  - `regular`: unchanged (34 pt track, 30 pt segments, `.subheadline`).
  - `compact`: 28 pt track, 24 pt segments, `.footnote` text, segment radius
    `Theme.controlCornerRadius - 2` as today. 28 pt matches the compact-toolbar height (`h-7`)
    in the UI rules. Vertical outer padding is 0.
- `horizontalInset: CGFloat = 16`, the outer horizontal padding. The sheet and the toolbar
  pass 0.

The 44 pt tap area stays in both sizes; a navigation bar is 44 pt tall, so it fits. Colours stay
on the existing `Theme.*` tokens. Each segment keeps its button label and `.isSelected` trait.

Rejected: a separate `CompactSegmentedSwitcher` view in `TerminalScreen.swift` (duplicates the
primitive; DR3 prefers extending it); keeping the outer 16 pt padding in the sheet (the ticket
asks for zero extra outer inset).

This is an additive change to a same-repo view with defaults. The four current call sites do not
change.

### D4 [planner-decided, H3] Peek/Fit toolbar toggle

In `TerminalScreen`, replace the `Picker` with:

```
SegmentedSwitcher(
    options: [TerminalMode.peek, .fit],
    selection: Binding(get: { model.mode }, set: { model.setMode($0) }),
    title: { $0 == .peek ? "Peek" : "Fit" },
    size: .compact,
    horizontalInset: 0
)
.frame(width: 104)
.accessibilityElement(children: .contain)
.accessibilityLabel("Terminal mode")
```

Width 104 pt (two 50 pt segments plus 2 pt padding) is narrower than today's 116 pt. That leaves
more room for `SourceBadge` and the menu, and the principal title already truncates
(`lineLimit(1)`). The order stays `SourceBadge`, toggle, menu. `TerminalMode` stays as it is: an
explicit option list avoids adding `CaseIterable` to `ConductorCore`.

### D5 [planner-decided, H3] Effort switcher in the sheet

Replace the `Picker` with
`SegmentedSwitcher(options: efforts, selection: effortBinding, title: displayEffort, horizontalInset: 0)`
at the `regular` size. Its edges then line up with the model cards, which sit inside the same
14 pt sheet padding. This matches the board's `#effort-seg` (`.seg` with 30 px buttons).

### D6 [planner-decided, H3] Add a `terminal-screen` screenshot

The builder hosts cannot run the Simulator, so CI is the only render. Today no screenshot shows
the terminal toolbar. After the `code-terminals` capture, the test attaches the discovered
`hexline-delivery` session, waits for the `Terminal mode` element, the `Peek` and `Fit` buttons
and the `tmux` source badge, captures `terminal-screen`, then
navigates back before it taps `Chats`. The fixture has no WebSocket, so the terminal body may show
a connecting or error state. Only the toolbar matters for this capture.

Update the counts together: the CI screen list gains `terminal-screen`, the `of 29` text becomes
`of 31`, and `AGENTS.md` says 31. Rejected: leave the toolbar unrendered (the collision with
`SourceBadge` and the menu is the main risk in the ticket).

## UI approval and Visual Delta

- **Boards:** `docs/design/ios-ux-overhaul.html` (on `origin/main`; same board as
  `docs/ios-ux-overhaul-board` @ c94dcb7). Its Model & Effort sheet (lines 883-912) shows the
  Effort control as `.seg` (lines 233-243): `--bg` track, 1 px `--border`, 2 px padding, 30 px
  buttons, active on `--card` with weight 600. `SegmentedSwitcher` already implements `.seg`.
- **Peek/Fit is a small change.** The approved terminal view
  (`docs/design/ios-discovery-and-resume.html` lines 688-708) does not draw the mode toggle. The
  toggle already exists. This change only re-skins it with the approved `.seg` style at compact
  size. There is no new layout, state or element, so the small-change bypass applies.
- **(a) Surface elevation:** the sheet stays on `Theme.popover`. The switcher track is
  `Theme.background` and the active segment is `Theme.card`, as in `.seg`. The toolbar keeps the
  bar appearance from `ThemeStore.applyBarAppearance()`.
- **(b) Shared primitives and heights:** `SegmentedSwitcher` regular (34/30 pt) in the sheet and
  compact (28/24 pt, `h-7`) in the toolbar.
- **(c) Legacy visuals removed:** both raw system segmented pills. With D1, the iOS 26 floating
  glass tab bar and glass navigation chrome are removed too.
- **Render recipe:** the `ui-evidence` CI job (`UITests/ScreenshotTests.swift`), which writes
  `<theme>-<screen>.png` for `notion-light` and `catppuccin-frappe`.

## Reuse

Search terms: `pickerStyle(.segmented)`, `SegmentedSwitcher`, `UIDesignRequires`, `PlistBuddy`,
`Picker(`.

- `SegmentedSwitcher` (`App/SegmentedSwitcher.swift`): **extended** with `size` and
  `horizontalInset` (D3). Current call sites are left as they are.
- `PlistBuddy` check pattern (`ci.yml:182-183`): **copied** for D2.
- `ScreenshotTests.capture` and `waitForSelected`: **reused** for D6.
- Sibling views: after this change no view uses `.pickerStyle(.segmented)`. No other
  duplicated segmented primitive was found.

## Tests

- No unit test. The change has no `ConductorCore` logic; `swift test` must still pass.
- The UI screenshot test is extended (D6). It runs in the `ui-evidence` job on the pull request.
  No integration test.

## Risks / Trade-offs

- **R1** [The terminal screen tries a WebSocket to the fixture host and shows an error or
  reconnect state] -> The capture waits for the toolbar only. If the error UI covers the toolbar
  or a dialog blocks the back navigation, dismiss it in the test. Do not add a WebSocket fixture.
- **R2** [On a narrow phone the 104 pt toggle, `SourceBadge` and the menu crowd the title] ->
  The title truncates. Check the `terminal-screen` PNG; shrink the width to no less than 92 pt if
  items overlap.
- **R3** [CI runs Xcode 16.4, so screenshots cannot prove iOS 26 behaviour] -> D2 proves the key
  ships. The operator checks the opt-out on device after merge.

## Open Questions

None.
