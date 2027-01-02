# Proposal: catppuccin-code-token

## Why

In Catppuccin Latte, Macchiato and Mocha the `code` token equals the page background, so inline
code, code blocks and tool cards have no visible fill. `ThemeCatalog.swift` on `origin/main` @
`f20a924` sets column 11 (`code`) equal to column 2 (`background`): Latte `e6e9ef` (line 185),
Macchiato `1e2030` (line 200), Mocha `181825` (line 202). The approved boards on `origin/main`
pin the same values (`ios-ux-overhaul.html:42,91,98`, `ios-chat-polish-preview.html:44`,
`ios-discovery-and-resume.html:42`, `ios-epic-chat.html:40`).

The operator chose each theme's crust shade (HARN-5344 Inbox, O1) and approved the rendered
board preview (HARN-5403 Inbox): Latte `#dce0e8`, Macchiato `#181926`, Mocha `#11111b`. The
approved board edits are commit `490dc3e` on `docs/ios-catppuccin-code-token-board` (draft PR
#27). Frappé was fixed the same way in HARN-5331 (PR #24).

## What Changes

- Copy the six approved `--code` edits from `origin/docs/ios-catppuccin-code-token-board`
  (`490dc3e`) into the four boards under `docs/design/`.
- Set the `code` column in `ThemeCatalog.swift` to `dce0e8` (Latte), `181926` (Macchiato) and
  `11111b` (Mocha).
- Extend `ThemeCatalogTests` with `code` assertions for the three themes.
- Close draft PR #27 after the implementation PR merges.

## Impact

- Code: `Packages/ConductorCore/Sources/ConductorCore/Theme/ThemeCatalog.swift` (3 values),
  `Packages/ConductorCore/Tests/ConductorCoreTests/ThemeCatalogTests.swift`.
- Docs: `docs/design/ios-ux-overhaul.html`, `ios-chat-polish-preview.html`,
  `ios-discovery-and-resume.html`, `ios-epic-chat.html` (6 lines).
- Behaviour: in the three themes, inline code, code blocks and tool cards sit one step below the
  page background. Every other theme, and every other token, is unchanged.
- Seeds: none. Ops: none.
- Left out: Conductor Web (`agentic-conductor`), handled by its own ticket under epic HARN-4897;
  a border on inline code; new screenshot captures (the 55-PNG CI contract is unchanged).
