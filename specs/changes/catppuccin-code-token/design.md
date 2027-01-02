# Design: catppuccin-code-token

## Context

`ThemeCatalog.palettes` holds one row of 15 hex values per theme, in this order: sidebar,
background, card, popover, foreground, muted-foreground, border, accent, primary,
primary-foreground, code, success, warning, destructive, comment-processing
(`origin/main` @ `f20a924`). `Theme.code` (`App/Theme.swift:15`) fills inline code
(`App/Chat/MessageText.swift:46`), code blocks (`App/Coding/MarkdownBlockView.swift:203`) and
tool cards (`App/Coding/ToolCallCard.swift:89,144`).

| Theme | Row (line) | sidebar | background | code now | code after |
| --- | --- | --- | --- | --- | --- |
| Catppuccin Latte | 185 | `dce0e8` | `e6e9ef` | `e6e9ef` | `dce0e8` |
| Catppuccin Macchiato | 200 | `181926` | `1e2030` | `1e2030` | `181926` |
| Catppuccin Mocha | 202 | `11111b` | `181825` | `181825` | `11111b` |

The approved board edits are commit `490dc3e` on `origin/docs/ios-catppuccin-code-token-board`
(one commit on top of `f20a924`; 4 files, 6 lines, only `--code` values change). This is a
re-plan after the HARN-5403 preview approval; the earlier attempts stopped for the preview (H1)
and then for the HARN-5403 dependency. The epic owner's replan request: "Include the six board
edits and Swift colours in one implementation PR, with Simulator evidence. No further preview
approval needed."

## Goals / Non-Goals

Goals:
- Latte, Macchiato and Mocha each have a `code` value distinct from `background`, in
  `ThemeCatalog.swift` and on the boards.
- The boards on `main` match the approved preview exactly.

Non-Goals:
- Conductor Web (another repository; the epic owner removed the cross-link because Web reads the
  approved preview directly).
- Any other theme or token, a border on inline code, new screenshot captures.

## Decisions

### D1 Values are the operator's (A choice)

Latte `dce0e8`, Macchiato `181926`, Mocha `11111b`, per the HARN-5344 Inbox answer (O1) and the
HARN-5403 preview approval. Each equals that row's existing `sidebar` column, the same pattern as
the Frappé fix (`specs/changes/frappe-code-token/design.md` D1, PR #24).

### D2 Board edits are copied from the approved commit, not retyped (A choice)

The coder applies `490dc3e` (for example `git cherry-pick 490dc3e` or
`git checkout 490dc3e -- docs/design/`) so the merged boards are byte-identical to the approved
preview. The check is `git diff origin/docs/ios-catppuccin-code-token-board -- docs/design/`
printing nothing.

Rejected: retyping the six lines by hand — it can drift from what the operator approved.

### D3 [planner-decided, H3] Extend the existing palette test with one parametrised check

Add a loop over the three themes in `ThemeCatalogTests` asserting `code` equals the new value and
differs from `background`, next to the existing Frappé assertion
(`testNotionLightAndCatppuccinFrappePalettesMatchTheWebRows`). No new test file.

Rejected:
- A catalogue-wide "`code != background` for all 17 themes" test: broader than the ticket; it
  is true today for all 17 after this change, but it adds a rule no ticket asked for.
- No test: the values would have no regression check.

### D4 [planner-decided, H3] Simulator evidence is the existing Light/Dark CI captures plus a manual render of the three themes when a Mac is available

The epic guardrail asks for Light (notion-light) and Dark (catppuccin-frappe) Simulator evidence,
and the `ui-evidence` CI job produces exactly 55 PNGs (`.github/workflows/ci.yml:268`,
`AGENTS.md`). Those captures do not show Latte, Macchiato or Mocha. The PR keeps the CI job green
and, when the build host can run the Simulator, attaches a manual `coding-thread` render of each
of the three themes (launch arguments `-ui-fixtures -theme.mode light -theme.light
catppuccin-latte`, or `-theme.mode dark -theme.dark catppuccin-macchiato` / `catppuccin-mocha`,
the same flags `UITests/ScreenshotTests.swift:14,22` uses). When it cannot, the PR body says so.

Rejected: adding three themes to `ScreenshotTests` — it changes the 55-PNG contract in CI and
`AGENTS.md` for a colour-value change.

## Risks

- R1: In each theme `sidebar` and `code` now share a value. A code block drawn on a
  sidebar-coloured surface would lose its fill. Chat messages sit on `Theme.background`, and code
  blocks keep their `Theme.border` stroke (same as Frappé, accepted in PR #24).
- R2: In Latte, `accent` is also `dce0e8`, so a code chip on an accent-filled row would not show
  a fill. This matches the approved board (`--accent: #dce0e8`) and Web's Latte accent.
- R3: The screenshot test checks that files exist, not their colours; the render check is visual.

## Reuse

- `ThemeCatalog.palettes` Latte, Macchiato, Mocha rows: extended in place (one column each). No
  new token or type.
- `Theme.code` and its users (`MessageText`, `MarkdownBlockView`, `ToolCallCard`): left as is;
  they already read the token.
- `ThemeCatalogTests`: extended (D3), per agent-practices DR3.
- Approved board commit `490dc3e`: reused as the source of the board edits (D2).
- `ScreenshotTests` / `ui-evidence` CI job: left as is (D4).

## Visual Delta

Boards: `docs/design/ios-chat-polish-preview.html` (`.md-inline-code`, Mocha `--code` line 44),
`docs/design/ios-ux-overhaul.html` (lines 42, 91, 98), `docs/design/ios-discovery-and-resume.html`
(line 42), `docs/design/ios-epic-chat.html` (line 40), as approved on
`docs/ios-catppuccin-code-token-board` @ `490dc3e`.

- (a) Surface elevation, per theme: code/sidebar < background < card < popover
  (Latte `dce0e8` < `e6e9ef` < `eff1f5` < `f8f9fc`; Macchiato `181926` < `1e2030` < `24273a` <
  `2e324a`; Mocha `11111b` < `181825` < `1e1e2e` < `292a3d`). Inline code and code blocks sit one
  step below the page. `bg-card` surfaces are not flattened.
- (b) Shared primitives: none change; no control-height change.
- (c) Legacy visual removed: the invisible code fill where `code` equalled the page.
- Kept difference: the board's 1px border around inline code is not drawn (as before, same as
  Frappé).

Small-change note: colour-token values from an approved board, no new layout or state.

## Test plan

- Unit: `ThemeCatalogTests` three-theme `code` check (D3). Fails before, passes after.
- UI evidence: existing `ui-evidence` job (Light notion-light, Dark catppuccin-frappe) stays green;
  three-theme render per D4.
