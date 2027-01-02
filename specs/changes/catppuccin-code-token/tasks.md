# Tasks: catppuccin-code-token

## 1. Boards

- [ ] 1.1 Apply the approved board commit `490dc3e` from
  `origin/docs/ios-catppuccin-code-token-board` to `docs/design/ios-ux-overhaul.html`,
  `docs/design/ios-chat-polish-preview.html`, `docs/design/ios-discovery-and-resume.html` and
  `docs/design/ios-epic-chat.html` (design D2). Change nothing else under `docs/design/`.
  Validation: `git diff origin/docs/ios-catppuccin-code-token-board -- docs/design/` prints
  nothing, and `git diff origin/main --stat -- docs/design/` shows 4 files, 6 lines changed.

## 2. Theme token

- [ ] 2.1 In `Packages/ConductorCore/Sources/ConductorCore/Theme/ThemeCatalog.swift`, change the
  11th column (`code`) of the Catppuccin Latte row from `e6e9ef` to `dce0e8`, of the Macchiato
  row from `1e2030` to `181926`, and of the Mocha row from `181825` to `11111b`. Leave every
  other column and theme as is.
  Validation: `git diff origin/main -- Packages/ConductorCore/Sources` shows exactly three
  changed rows, each differing only in column 11.
- [ ] 2.2 In `Packages/ConductorCore/Tests/ConductorCoreTests/ThemeCatalogTests.swift`, add to
  `testNotionLightAndCatppuccinFrappePalettesMatchTheWebRows` (or a sibling test in the same
  class) a loop over `(.catppuccinLatte, "dce0e8")`, `(.catppuccinMacchiato, "181926")`,
  `(.catppuccinMocha, "11111b")` asserting `palette.code == RGB(hex:)` and
  `palette.code != palette.background` (design D3).
  TC: `ThemeID.catppuccinLatte/.catppuccinMacchiato/.catppuccinMocha.palette` → `code` is
  `dce0e8` / `181926` / `11111b` and differs from `background`.
  Validation: `cd Packages/ConductorCore && swift test --filter ThemeCatalogTests` passes.

## 3. Verification

- [ ] 3.1 Run `cd Packages/ConductorCore && swift test` (all pass) and confirm the PR's unit,
  Simulator build and `ui-evidence` CI jobs are green (Light notion-light and Dark
  catppuccin-frappe captures, 55 PNGs).
- [ ] 3.2 Render: when the build host can run the iOS Simulator, launch the app with
  `-ui-fixtures` and the theme flags in design D4 for `catppuccin-latte`,
  `catppuccin-macchiato` and `catppuccin-mocha`, capture the Coding thread, and compare each
  against `docs/design/ios-chat-polish-preview.html` and `docs/design/ios-ux-overhaul.html`
  (inline code and code blocks one step darker than the page). Fix mismatches or state kept
  differences (no inline-code border). Write `## UI evidence` in the PR body with the CI
  artifact link and the three renders, or say the three-theme render was not possible on the
  host.
- [ ] 3.3 After the implementation PR merges, close draft PR #27
  (`docs/ios-catppuccin-code-token-board`) unmerged with a comment naming the merged PR.
  Validation: `gh pr view 27 --json state` reports `CLOSED`.
