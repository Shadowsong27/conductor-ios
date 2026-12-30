# Proposal: Catppuccin Frappé inline code gets a visible background (HARN-5331)

## Why

In Catppuccin Frappé, inline code in chat has no visible background. The `code` token and
the page `background` token have the same value, `#292c3c`.

Evidence (`origin/main` @ `893a784`):

- `Packages/ConductorCore/Sources/ConductorCore/Theme/ThemeCatalog.swift:198`: the Frappé row
  is `232634 292c3c … 303446 292c3c …`. Column 2 (`background`) and column 11 (`code`) are both
  `292c3c`.
- `App/Chat/MessageText.swift:46` paints inline code with `Theme.code`. On a `Theme.background`
  page it cannot be seen. Code blocks (`App/Coding/MarkdownBlockView.swift:203`) and tool cards
  (`App/Coding/ToolCallCard.swift:89,144`) also fill with `Theme.code`, but their border keeps
  them readable.
- Both approved boards give Frappé `--code: #232634`:
  `docs/design/ios-chat-polish-preview.html:37` and `docs/design/ios-ux-overhaul.html:84`.
- Conductor Web has the same bug: `frontend/src/index.css:602` in `agentic-conductor`
  (`origin/main` @ `d407f8dd5`) sets Frappé `--code: #292c3c`. That is why iOS copied it.

## What Changes

- Change the Frappé `code` column in `ThemeCatalog.swift` from `292c3c` to `232634`, the value
  on the approved boards.
- Update the pinned Frappé `code` assertion in `ThemeCatalogTests.swift` to `232634`.

## Impact

- Code: 1 source file and 1 test file in `Packages/ConductorCore`. There is no App code change.
  Every user of `Theme.code` (inline code, code blocks, tool cards) gets the darker value in
  Frappé only.
- Behaviour: in Frappé, inline code shows a darker chip on the page. It is the same colour as
  the sidebar chrome.
- Seeds and docs: none.
- Left out:
  - Catppuccin Latte, Macchiato and Mocha have the same `code == background` bug in iOS and Web.
    The approved boards pin those values equal (Latte `e6e9ef`, Mocha `181825`), so changing
    them needs a human value choice. A follow-up ticket is declared for it.
  - Web parity for Frappé (`agentic-conductor`) is another repository. A follow-up ticket is
    declared for it.
  - The board's 1px border around inline code is not added. `AttributedString` runs cannot
    draw a border, and the ticket asks only for a visible background.
