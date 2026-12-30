## Why

The iOS chat transcript is hard to read. H3 headings are smaller than body text, the operator's own message is greyed out while the agent runs, tool groups open and close by themselves, and an expanded `read_file` row shows only its name. HARN-5173 asks for seven changes against an approved board. This is Part 1 of 2: the transcript.

## What Changes

- One chat type scale (19 / 17 / 15.5 / 15 / 13 / 12 / 11 pt), applied to the transcript of Coding Chat, Epic Chat and Conductor Chat (required change 3).
- The sent user message keeps full contrast while the agent runs, in all three chats (required change 4).
- Every tool group starts collapsed, also while it runs. Its header counts first: `5 steps · 4 done, 1 running`, then `4 steps · 3 reads, 1 search` (required change 5).
- Claude, Antigravity, Codex and MCP tool names map to the same verb classes (required change 5).
- `inputText`, `resultText` and `resultChars` are decoded from stored messages and live events. An expanded tool row shows its path, line range, command or query, result size and a bounded preview (required change 6).
- The live status becomes one calm line with the elapsed time on the right.
- The approved board is copied into `docs/design/`, and the screenshot job covers an expanded `read_file` row in light and dark.

Part 2 (declared ticket `composer-pickers-queue`) holds required changes 1, 2 and 7: the composer card, the Model and Effort controls, and the editable queue.

## Impact

- `Packages/ConductorCore`: tool models, live turn, tool groups, status text; three new small files.
- `App/Chat`, `App/Coding`, `App/Epic`: transcript views only. The composer, the pickers and the queued card do not change here.
- `App/UIFixtures.swift`, `UITests/ScreenshotTests.swift`, `.github/workflows/ci.yml`, `AGENTS.md`: screenshot count 45 to 47.
- No server change. The wire fields already exist.
