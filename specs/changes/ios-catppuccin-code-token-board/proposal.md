# Proposal: ios-catppuccin-code-token-board

## Why

On the approved iOS boards, the Catppuccin Latte, Macchiato and Mocha themes set `--code` to the
same value as `--bg`. Inline-code chips, code blocks and tool-detail cards therefore have the
same fill as the page, and only their 1px border shows where they are
(`origin/main` @ `f20a924`):

| Board line | Theme | `--bg` | `--code` |
| --- | --- | --- | --- |
| `docs/design/ios-ux-overhaul.html:42` | catppuccin-latte | `#e6e9ef` | `#e6e9ef` |
| `docs/design/ios-ux-overhaul.html:91` | catppuccin-macchiato | `#1e2030` | `#1e2030` |
| `docs/design/ios-ux-overhaul.html:98` | catppuccin-mocha | `#181825` | `#181825` |
| `docs/design/ios-chat-polish-preview.html:44` | catppuccin-mocha | `#181825` | `#181825` |
| `docs/design/ios-discovery-and-resume.html:42` | catppuccin-latte | `#e6e9ef` | `#e6e9ef` |
| `docs/design/ios-epic-chat.html:40` | catppuccin-latte | `#e6e9ef` | `#e6e9ef` |

The Frappé theme had the same defect and was fixed in HARN-5331 (`specs/changes/frappe-code-token`)
by using the theme's sidebar (crust) shade. In HARN-5344 (option O1) the operator chose the same
pattern for the other three themes. On HARN-5386 the operator answered "O2 Preview first: push
the six board edits on a preview branch, show all three themes for approval, then build."
HARN-5386 (the `ThemeCatalog.swift` change) waits for that approval.

## What Changes

- Create the branch `docs/ios-catppuccin-code-token-board` from `origin/main` and change exactly
  six `--code:` values on it, one per line in the table above: Latte `#e6e9ef` → `#dce0e8`,
  Macchiato `#1e2030` → `#181926`, Mocha `#181825` → `#11111b`.
- Render each changed board in the theme it changes, before and after (six board/theme pairs),
  and capture PNGs of the code surfaces (inline code, code blocks, tool details).
- Push the PNGs to a separate evidence branch, so the board branch diff stays at six lines.
- Push the board branch, open it as a draft pull request marked "do not merge", and stop the
  item for operator approval in the Inbox with the branch link and the six PNG pairs.

## Impact

- Files: four board files under `docs/design/`: three lines in `ios-ux-overhaul.html` and one
  line in each of the other three, six lines in total. No Swift, no project file, no
  test.
- Behaviour: none in the app. On the boards, the code surfaces in Latte, Macchiato and Mocha
  move one step below the page, as Frappé already does.
- Not merged: the board branch is not merged to `main`. HARN-5386 merges these six edits together
  with the `ThemeCatalog.swift` change in one pull request.
- Left out: the `ThemeCatalog.swift` values (HARN-5386), Conductor Web's tokens (another
  repository), every other theme, and every other board line.
