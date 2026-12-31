# Tasks: ios-catppuccin-code-token-board

## 1. Board edits

- [ ] 1.1 Create branch `docs/ios-catppuccin-code-token-board` from `origin/main` (`f20a924` or
  later) and use it as the build branch (design D5). Do not create a `feat/` branch, and do not
  carry `specs/changes/ios-catppuccin-code-token-board/` onto it.
  Validation: `git log --oneline origin/main..HEAD` is empty before 1.2.
- [ ] 1.2 Change exactly these six `--code:` values and nothing else (design D1):
  `docs/design/ios-ux-overhaul.html:42` catppuccin-latte `#e6e9ef` → `#dce0e8`;
  `docs/design/ios-ux-overhaul.html:91` catppuccin-macchiato `#1e2030` → `#181926`;
  `docs/design/ios-ux-overhaul.html:98` catppuccin-mocha `#181825` → `#11111b`;
  `docs/design/ios-chat-polish-preview.html:44` catppuccin-mocha `#181825` → `#11111b`;
  `docs/design/ios-discovery-and-resume.html:42` catppuccin-latte `#e6e9ef` → `#dce0e8`;
  `docs/design/ios-epic-chat.html:40` catppuccin-latte `#e6e9ef` → `#dce0e8`.
  Commit once: `docs(design): set Catppuccin Latte/Macchiato/Mocha --code to the crust shade (HARN-5403)`.
  Validation: `git diff --numstat origin/main -- docs/design` shows `3 3` for
  `ios-ux-overhaul.html` and `1 1` for each of the other three files.

## 2. Render preview

- [ ] 2.1 In a scratch directory outside the worktree, render the six board/theme pairs from
  design D2 with Playwright Chromium as design D3 describes: "before" from the `origin/main` file
  (`git show origin/main:<path> > before/<file>`), "after" from the branch file; set
  `dataset.theme`, add class `open` to every `.tool-item`, viewport 430×932 at device scale 2,
  and capture the region holding the code surfaces (ux-overhaul lines 316-341 classes,
  chat-polish lines 212-277 classes, epic-chat `.msg-prose code`, discovery-and-resume the first
  viewport, which has no code surface: design Context).
  Validation: 12 PNG files named `<board>--<theme>--before.png` / `--after.png` exist; in each
  "after" PNG except discovery-and-resume the code fill differs from the page fill (sample one
  pixel of each and record the hex values); the discovery-and-resume pair is identical.
- [ ] 2.2 Create `docs/ios-catppuccin-code-token-board-evidence` from `origin/main`, commit the 12
  PNGs under `evidence/HARN-5403/` (design D4), and push it.
  Validation: `git ls-remote origin docs/ios-catppuccin-code-token-board-evidence` returns a sha,
  and `git ls-tree --name-only origin/docs/ios-catppuccin-code-token-board-evidence evidence/HARN-5403/`
  lists 12 files.

## 3. Preview and approval

- [ ] 3.1 Push `docs/ios-catppuccin-code-token-board` and check the diff.
  Validation: `git diff origin/main..origin/docs/ios-catppuccin-code-token-board | grep -E '^[+-][^+-]'`
  prints 12 lines (6 removed, 6 added), each containing `--code:`.
- [ ] 3.2 Open a **draft** PR from `docs/ios-catppuccin-code-token-board` to `main` titled
  `docs(design): preview Catppuccin Latte/Macchiato/Mocha --code (HARN-5403) — do not merge`.
  The body lists the six line changes, a `## UI evidence` section with a before/after link pair
  for each of the six board/theme pairs (blob URLs on the evidence branch), the sampled hex
  values and a note that the discovery-and-resume pair is unchanged because no rule reads
  `--code` there, and states that HARN-5386 merges these edits with `ThemeCatalog.swift` and that this PR
  is closed then.
  Validation: `gh pr view --json isDraft,title` shows `isDraft: true` and the title above.
- [ ] 3.3 Do not merge. End the build with `report_outcome(verdict="needs_input")` and
  `gate_reason` starting `approval: HARN-5403 Catppuccin --code board preview:` followed by the
  branch link, the PR link and the six PNG pair links, asking the operator to approve or name
  other values (design D5). Do not report `proceed`.
  Validation: the PR is still open and unmerged after the report
  (`gh pr view --json state` shows `OPEN`).
