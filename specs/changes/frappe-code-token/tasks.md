# Tasks: frappe-code-token

## 1. Theme token

- [ ] 1.1 In `Packages/ConductorCore/Sources/ConductorCore/Theme/ThemeCatalog.swift`, change the
  Catppuccin Frappé row's 11th column (`code`) from `292c3c` to `232634`. Leave the other 14
  columns and every other theme as they are.
  Validation: the Frappé row reads
  `232634 292c3c 303446 3a3f54 c6d0f5 b5bfe2 454a60 414559 ca9ee6 303446 232634 a6d189 ef9f76 e78284 8caaee`.
- [ ] 1.2 In `Packages/ConductorCore/Tests/ConductorCoreTests/ThemeCatalogTests.swift`, change
  `XCTAssertEqual(frappe.code, RGB(hex: "292c3c"))` to `RGB(hex: "232634")`.
  TC: `ThemePalette` for `.catppuccinFrappe` → `code` is `232634` and differs from `background`
  `292c3c`.
  Validation: `cd Packages/ConductorCore && swift test --filter ThemeCatalogTests` passes.

## 2. Verification

- [ ] 2.1 Run `cd Packages/ConductorCore && swift test` (all tests pass), and check that the PR's
  `ui-evidence` CI job is green.
- [ ] 2.2 Render: open the `coding-thread` screenshot for `catppuccin-frappe` from the
  `ios-simulator-screenshots` artifact and compare it against
  `docs/design/ios-chat-polish-preview.html` (`.md-inline-code`, Frappé `--code: #232634`).
  Check that the inline code chips (`System`, `notion-light`, `catppuccin-frappe`) show a darker
  background than the page. Fix any mismatch, or state the kept difference (no 1px border on
  inline code). Write `## UI evidence` in the PR body with the capture.
