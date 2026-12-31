# Design: ios-catppuccin-code-token-board

## Context

The four approved boards (`AGENTS.md`, "Approved visual boards") each define CSS custom properties
per theme in an `html[data-theme="…"]` block. `--code` is the fill of every code surface. Facts at
`origin/main` @ `f20a924`:

- `docs/design/ios-ux-overhaul.html` defines all three themes. Latte (lines 39-45): `--sidebar:
  #dce0e8; --bg: #e6e9ef; … --code: #e6e9ef`. Macchiato (88-94): `--sidebar: #181926; --bg:
  #1e2030; … --code: #1e2030`. Mocha (95-101): `--sidebar: #11111b; --bg: #181825; … --code:
  #181825`. Code surfaces: `.tool-detail` (line 316, shown only when its `.tool-item` has class
  `open`, line 319), `.md code.inline` (line 328), `.code-box` (line 341).
- `docs/design/ios-chat-polish-preview.html` defines Mocha (lines 41-44, same values) but not
  Latte or Macchiato. Code surfaces: `.md-inline-code` (line 214), line 218, `.tool-range`
  (line 272), `.tool-detail` (line 277). Its theme switch is a `<select>` (line 517) that sets
  `document.documentElement.dataset.theme`.
- `docs/design/ios-discovery-and-resume.html` defines Latte (lines 39-42) but not Macchiato or
  Mocha. Its theme buttons set `dataset.theme` (line 1047). It defines `--code` but no rule reads
  it (`grep -n -- '--code'` matches only the four token lines 21, 28, 35, 42), so its Latte edit
  keeps the token consistent across boards and changes no pixel.
- `docs/design/ios-epic-chat.html` defines Latte (lines 37-40) but not Macchiato or Mocha. Code
  surface: `.msg-prose code` (line 236). Its theme buttons set `dataset.theme` (line 918).

In each of these six blocks `--code` equals `--bg`. The ticket (HARN-5403) names the six lines
and their new values, which the operator chose in HARN-5344 O1: each theme's sidebar (crust)
shade, the pattern HARN-5331 used for Frappé (`specs/changes/frappe-code-token/design.md` D1,
`ios-ux-overhaul.html:84` `--code: #232634` = Frappé `--sidebar`).

Both eligible hosts (`devmachine`, `macbookpro-13`) hold the `playwright` tag, and the
Playwright Chromium build is installed on this host (`~/.cache/ms-playwright/chromium-1248`).

## Goals / Non-Goals

Goals:
- Branch `docs/ios-catppuccin-code-token-board` whose diff against `origin/main` is exactly six
  changed lines, all `--code:`.
- Before/after PNGs for the six board/theme pairs, where "after" shows the code surface distinct
  from the page.
- The operator sees the branch link and the PNG pairs in the Inbox and approves them (or names
  other values).

Non-Goals:
- Merging to `main` (HARN-5386 merges the board edits with `ThemeCatalog.swift`).
- `ThemeCatalog.swift` or any Swift change (HARN-5386).
- Conductor Web tokens (another repository).
- Adding Latte/Macchiato blocks to the boards that do not define those themes.

## Decisions

### D1 The six values come from the ticket (A choice)

Latte `#e6e9ef` → `#dce0e8`, Macchiato `#1e2030` → `#181926`, Mocha `#181825` → `#11111b`, per
the ticket text (operator choice HARN-5344 O1). Each new value equals the same block's
`--sidebar` (evidence: the lines quoted in Context). It keeps the order sidebar = code < bg <
card, as Frappé does on `main`.

### D2 Six render pairs: each changed board in each theme it changes (A choice)

The ticket says to render "in each of the three themes". A board that has no block for a theme
falls back to its `:root` values, so rendering it in that theme would show nothing this change
touches. The pairs are therefore the six changed lines: ux-overhaul × Latte, Macchiato, Mocha;
chat-polish × Mocha; discovery-and-resume × Latte; epic-chat × Latte. This is the "six PNG
pairs" the ticket asks for, and all three themes are shown. The discovery-and-resume pair is
expected to be identical before and after (Context: no rule reads `--code` there); the PR body
and the gate say so, so the operator does not read it as a failed render.

### D3 [planner-decided, H3] Render with Playwright Chromium, theme set from the page script

The repository has no render recipe for HTML boards (`scripts/` holds only
`build-sideload.sh`). The render uses Playwright (the `playwright` host tag) from a scratch
directory outside the worktree: open the board with `file://`, set
`document.documentElement.dataset.theme = '<theme>'` through `page.evaluate`, add class `open`
to every `.tool-item` (so `.tool-detail` is visible on ux-overhaul), and screenshot the element
or region that holds the code surfaces (`.md-inline-code`, `.md code.inline`, `.code-box`,
`.tool-detail`, `.tool-range`, `.msg-prose code`). "Before" renders the `origin/main` file,
"after" renders the branch file, with the same viewport (430×932, device scale 2) and the same
clip. No script and no package is committed.

Rejected:
- Committing a render script to the repository: the board branch must stay at six lines, and a
  new tool is out of scope.
- Clicking the board's own theme controls: each board uses a different control (select, buttons),
  and setting `dataset.theme` is what all four controls do.

### D4 [planner-decided, H3] PNGs live on a separate evidence branch

The board branch must show exactly six changed lines, so the PNGs cannot be committed there.
They are committed on `docs/ios-catppuccin-code-token-board-evidence`, created from `origin/main`,
under `evidence/HARN-5403/` with names `<board>--<theme>--before.png` and
`<board>--<theme>--after.png` (12 files). The draft PR body and the approval gate link to them by
GitHub blob URL. HARN-5386 does not merge this branch; it is deleted after approval.

Rejected:
- Committing the PNGs on the board branch: breaks the six-line diff the ticket's Verification
  checks.
- Uploading images into the PR body: GitHub's image upload is not available from `gh`.

### D5 [planner-decided, H3] The build stops at an approval gate instead of merging

The `code-change` DAG sends a builder `proceed` to `review-and-merge`, which merges. The ticket
says not to merge. So the board branch is used as the build branch (the ticket names it; it is
not a `feat/` branch), the PR is opened as a **draft** titled
`docs(design): preview Catppuccin Latte/Macchiato/Mocha --code (HARN-5403) — do not merge`, and
the build ends with `report_outcome(verdict="needs_input", gate_reason="approval: …")` carrying
the branch link, the PR link and the six PNG pair links. The operator approves (or names other
values) in the Inbox. The spec files of this change are **not** carried onto the board branch.

Rejected:
- Reporting `proceed`: `review-and-merge` would merge the board edits to `main` before the
  approval and apart from HARN-5386.
- No PR at all: the builder's process always opens one, and a draft PR is a readable place for
  the diff and the evidence links.

## Risks

- R1: After the operator approves the gate, the daemon could resume the item into
  `review-and-merge`. Mitigation: the PR is a draft and its title says "do not merge"; the gate
  text says that HARN-5386 merges the edits and that this PR is closed when HARN-5386 merges.
- R2: Latte `--code` now equals `--accent` (`#dce0e8`) and `--sidebar` in that block. A code
  surface on an accent or sidebar fill (for example `.md-table th` uses `--sidebar`, line 337)
  would lose its fill; code surfaces keep their 1px `--border`. The PNGs show this for the operator.
- R3: The builder carries spec files onto its branch by habit. Task 1.1 forbids it; the diff
  check in task 3.1 catches it.

## Reuse

- The four board files: extended in place (one value per changed line). No new token, block or
  theme.
- The boards' theme switch (`dataset.theme`): reused by setting the same attribute from the
  render script (D3). Left as is.
- `specs/changes/frappe-code-token` pattern (crust shade for `--code`): copied for the three other
  Catppuccin themes, per the operator's HARN-5344 O1 choice.
- Render tooling: none found in the repository (searched `scripts/`, `docs/design/` for
  `playwright`, `screenshot`, `render`); Playwright on the host is used, nothing is added.

## Visual Delta

Boards: `docs/design/ios-ux-overhaul.html`, `docs/design/ios-chat-polish-preview.html`,
`docs/design/ios-discovery-and-resume.html`, `docs/design/ios-epic-chat.html` (the approved
boards; this change edits them, and the operator's approval of the preview is the board approval
for the new values).

- (a) Surface elevation: Latte `#dce0e8` (code, sidebar) < `#e6e9ef` (bg) < `#eff1f5` (card);
  Macchiato `#181926` < `#1e2030` < `#24273a`; Mocha `#11111b` < `#181825` < `#1e1e2e`. Code
  surfaces move one step below the page. `--card` and `--popover` do not change.
- (b) Shared primitives and control heights: none change.
- (c) Legacy visual removed: code surfaces whose fill equals the page.

Small-change note: six colour-token values from an operator choice, no layout and no state. The
render task (2.x) is the comparison, and the operator approves it.

## Test plan

No TC: this is a document change. Its proof is the diff check in task 3.1 and the operator's
approval of the PNGs.
