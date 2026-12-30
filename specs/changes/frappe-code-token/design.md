# Design: frappe-code-token

## Context

`ThemeCatalog` ports the 17 Conductor Web palettes. Each row is a string of 15 hex values in
this order: sidebar, background, card, popover, foreground, muted-foreground, border, accent,
primary, primary-foreground, code, success, warning, destructive, comment-processing
(`ThemeCatalog.swift:99-119`, `origin/main` @ `893a784`). In the Frappé row (line 198), `code`
(column 11) equals `background` (column 2), `292c3c`. `Theme.code` (`App/Theme.swift:15`) is the
background of inline code (`App/Chat/MessageText.swift:46`), code blocks
(`App/Coding/MarkdownBlockView.swift:203`) and tool cards (`App/Coding/ToolCallCard.swift:89,144`).

I checked every theme in iOS (`ThemeCatalog.swift`) and in Web (`agentic-conductor`
`frontend/src/index.css` @ `d407f8dd5`). The two match column for column. `code == background`
holds in four themes:

| Theme | background | code | Board value |
| --- | --- | --- | --- |
| Catppuccin Latte | `e6e9ef` | `e6e9ef` | `e6e9ef` (ios-ux-overhaul.html:42) |
| Catppuccin Frappé | `292c3c` | `292c3c` | **`232634`** (ios-ux-overhaul.html:84, ios-chat-polish-preview.html:37) |
| Catppuccin Macchiato | `1e2030` | `1e2030` | not on a board |
| Catppuccin Mocha | `181825` | `181825` | `181825` (ios-chat-polish-preview.html:44) |

In the other 13 themes `code` differs from `background`.

## Goals / Non-Goals

Goals:
- In Frappé, inline code shows a background that is visible against the page.
- The Frappé `code` token matches the approved boards.

Non-Goals:
- Latte, Macchiato and Mocha (see D3).
- Changing Conductor Web (another repository, see D2).
- A border on inline code, or any other change to how inline code is drawn.

## Decisions

### D1 Frappé `code` becomes `#232634` (A choice, approved board)

The value is taken from the approved boards: `docs/design/ios-chat-polish-preview.html:37` and
`docs/design/ios-ux-overhaul.html:84` (the epic's board, commit `c94dcb7`, copied on
`origin/main`). Both set `--code: #232634`. It is darker than the page (`292c3c`), it matches the
Catppuccin "crust" shade that Frappé already uses for `sidebar`, and it keeps the code surface
below `card` (`303446`), so code blocks stay inset like they do in the other dark themes.

Rejected:
- `#303446` (the card shade): lighter than the page. It is not the board value, and code blocks
  inside cards would disappear.
- A new colour mixed from the palette: no board or Web source supports it.

### D2 [planner-decided, H3] iOS leaves Web parity for this one token; Web gets a follow-up

The epic guardrail says to port exact Web tokens. Web's Frappé `--code: #292c3c` is the same
defect, and the approved board, which is the more specific operator-approved source, already
departs from it. iOS follows the board now. A follow-up ticket for `agentic-conductor` is
declared to bring Web to `#232634`, so the two match again. Editing Web here would be a second
repository (directive rule 5).

Rejected:
- Keep `#292c3c` for parity: inline code stays invisible, so the ticket would not be done.
- Hold the iOS fix until Web changes: it delays a fix on a board-approved value for no gain.

### D3 [planner-decided, H3] Fix only Frappé; file the other three themes as a follow-up

The ticket names Frappé only (A2: keep what the ticket names). For Latte and Mocha the approved
boards pin `code == background`, and Macchiato has no board value. Choosing new values for them
is a visual choice the boards do not answer. It is filed as an Intake ticket for a human to
shape, so nothing is cut from this ticket's scope.

## Risks

- R1: Frappé `sidebar` and `code` now share `232634`. A code block drawn on a sidebar-coloured
  surface would lose its fill. No chat surface uses `Theme.sidebar` as the message background
  (messages sit on `Theme.background`, and user bubbles mix primary over card), and code blocks
  keep their `Theme.border` stroke.
- R2: The screenshot UI test checks that the PNG files exist, not their colours. The evidence is
  a visual check of the Frappé `coding-thread` capture. The fixture `richText`
  (`App/UIFixtures.swift:191`) has inline code (`System`, `notion-light`, `catppuccin-frappe`).

## Reuse

- `ThemeCatalog.palettes` Frappé row: extended in place (one column value). No new token and no
  new type.
- `Theme.code` and its users (`MessageText`, `MarkdownBlockView`, `ToolCallCard`): left as they
  are. They already read the token.
- `ThemeCatalogTests.testNotionLightAndCatppuccinFrappePalettesMatchTheWebRows` Frappé assertions: the existing assertion is extended. No
  new test (per the operator's ruling on tests).

## Visual Delta

Board: `docs/design/ios-chat-polish-preview.html` (`.md-inline-code`, line 212, and the sample at
line 608) and `docs/design/ios-ux-overhaul.html`.

- (a) Surface elevation in Frappé: sidebar `232634` < background `292c3c` < card `303446` <
  popover `3a3f54`. After the change, inline code and code blocks sit on `--code` `232634`, one
  step below the page, as on the board. `bg-card` surfaces are not changed or flattened.
- (b) Shared primitives: none change. There are no control-height changes.
- (c) Legacy visual removed: the invisible inline-code chip, where the code colour was the same
  as the page.
- Kept difference: the board's 1px `--border` around inline code is not drawn
  (`AttributedString` has no run border). This is out of scope and was the case before.

Small-change note: this is a colour-token value from an existing approved board, with no new
layout or state. The board still binds, and the render task checks against it.

## Test plan

- Unit: `ThemeCatalogTests` Frappé `code` assertion becomes `232634` (it fails before the change
  and passes after). There is no other new TC.
- UI evidence: the existing `ScreenshotTests.testCatppuccinFrappeScreensAndNordSwitch` →
  `coding-thread` capture for `catppuccin-frappe`. It is covered by the existing screenshot test,
  and the comparison is visual.
