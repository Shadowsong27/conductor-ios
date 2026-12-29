# Tasks: ios-herdr-discovery-and-resume-existing

<!-- opsx:tdd-header:begin -->
## Test rule for this change

A test case (TC) in this file names a behaviour that must hold. It is not a request for a new test function.

1. Before you write a test, find the tests that already drive the same code. Extend one, or add a parametrize row.
2. Write a new test function only for a behaviour that no existing test fails on.
3. See each new test fail without your change. A test that passes before the change proves nothing.
4. Cover every TC: with a new test, with an extended test, or with a note under the task, `covered by <test name>`.
5. State two numbers in the pull request: new unit test functions and added source lines. Above 5 new tests and above 1 test for each 10 added source lines, state the reason.
6. A task on a Makefile, a prompt, a document, a preset or a migration gets no unit test. Its proof is the command in its Validation line, run and quoted in the pull request.

The `testing` context has the full rules. It wins over any other test instruction in this file.
<!-- opsx:tdd-header:end -->

<!-- opsx:repos-table:begin -->
## Repositories & Branches

| Repo | Path | Branch | Role |
|------|------|--------|------|
| `conductor-ios` | `the prepared workspace` | `feature branch from main` | Code changes — ConductorCore, App, UI tests, CI screenshot list, AGENTS.md and the board copy |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the HARN-4946 and HARN-4948 API contracts, read only |
<!-- opsx:repos-table:end -->


File count: 34 files added or edited, not counting `specs/`. Core sources 9, core tests 7, App 14,
and UI test, CI, AGENTS.md and board 4. It fits in one part.

## 1. Terminal discovery core

<!-- opsx:phase-summary:1:begin -->
**Goal**: Read herdr and tmux sessions and build their WebSocket target in tested, UI-free code.
**Input**: main at 0a447f5; server contract HARN-4946
**Output**: Extended ExternalTerminal, TerminalTarget, InboxSession and a new DiscoveredSessions
**Validation**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
<!-- opsx:phase-summary:1:end -->


- [ ] 1.1 Extend `Models/TerminalModels.swift`. Add `ExternalTerminalSource` (`tmux|herdr|unknown`,
      lenient, default `.tmux`), `HerdrAgentStatus`, `HerdrAgent` and `HerdrWorkspace`. Add
      `source`, `workspaces` (lossy, default `[]`) and `agentCount` to `ExternalTerminal`, keeping
      its memberwise init source-compatible with defaults (design D1)
- [ ] 1.2 Change `TerminalTarget.external` to `external(name:source:workspaceId:)` with defaults.
      In `ConductorAPIClient.terminalStreamRequest`, append `source=herdr` and a percent-encoded
      `workspace_id` only for herdr. Leave the tmux query byte-identical (D2, R2)
- [ ] 1.3 In `Inbox/SessionInboxSorter.swift`, make `InboxSession.id` `external:<source>:<name>`,
      and make `target` carry the source. Add `Inbox/DiscoveredSessions.swift` with
      `ExternalFilter`, counts, filter, herdr-first order, `rollupStatus` and the D3 meta texts
- [ ] 1.4 Extend `ModelDecodingTests`, `ConductorAPIClientTests` and `SessionInboxSorterTests`, and
      add `DiscoveredSessionsTests`, for the TCs of phase 1
<!-- opsx:tdd:1.4:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter 'ModelDecodingTests|ConductorAPIClientTests|SessionInboxSorterTests|DiscoveredSessionsTests'
  - **Expected Output**: Exit 0. Every new or extended test passes and failed before the change.
  - **Validation**: Zero failed tests. The PR states the count of new test functions and added source lines.
  - **Test Cases (behaviours to cover):**
    - TC1: decode a /api/v1/terminals/external body with (a) a tmux row with no source key, (b) a herdr row with 2 workspaces, agents and agent_count, (c) a row with source "zellij" and one malformed workspace → (a) source .tmux, empty workspaces; (b) source .herdr, 2 workspaces with tab_count, agent_count and status; (c) source .unknown("zellij"), the malformed workspace dropped, the list kept (extend testDecodesFullMobileSummaryTerminalListAndExternalList)
    - TC2: terminalStreamRequest for .external(name: "default", source: .herdr, workspaceId: "w 1"), .external(name: "default", source: .herdr) and .external(name: "ops") → URL query is cols&rows&observe&source=herdr&workspace_id=w%201; then the same with source=herdr and no workspace_id; tmux query unchanged from today (extend testTerminalStreamRequestBuildsWSSURLWithEncodedTargetAndHeaders)
    - TC3: InboxSession built from a herdr and a tmux ExternalTerminal both named "main" → two distinct ids external:herdr:main and external:tmux:main, and each target carries its own source
    - TC4: DiscoveredSessions counts/filter/ordered over 2 herdr + 2 tmux sessions with filter all, herdr, tmux → counts (4,2,2); each filter returns only its source; ordered lists herdr rows before tmux rows, and keeps priority then activity order within a source
    - TC5: rollupStatus over herdr workspaces with statuses {blocked,working}, {working,done}, {done,idle}, {idle}, [] → blocked, working, done, idle, unknown
    - TC6: metaText for a herdr session (3 workspaces, agent_count 11), a herdr session (1 workspace, agent_count 0, idle), a workspace (5 tabs, 1 agent agy done), a workspace (4 agents, first codex idle), a tmux row (python3, 1 window, 0 attached) → "3 workspaces · 11 agents", "1 workspace · idle", "5 tabs · agy done", "4 agents · codex idle", "python3 · 1 win · 0 attached"
<!-- opsx:tdd:1.4:end -->

## 2. Resume-existing core

<!-- opsx:phase-summary:2:begin -->
**Goal**: Read external coding sessions, choose a resume target and mark imported history in tested code.
**Input**: Phase 1; server contract HARN-4948
**Output**: ExternalCodingSession, resumeSessionId, CodingMessage.imported, ResumeExistingCore, ImportedHistory and the resumed-id set
**Validation**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
<!-- opsx:phase-summary:2:end -->


- [ ] 2.1 In `Models/CodingChatModels.swift`, add `ExternalCodingSession` (`session_id`,
      `harness`, `title`, `cwd?`, `updated_at`, `in_herdr`, `coding_chat_id?`; a lossy list), add
      `resumeSessionId` to `CodingChatCreate` (encoded only when set), and add `imported` to
      `CodingMessage` (lenient, default false) (D6, D8)
- [ ] 2.2 Add `externalCodingSessions(limit:)` to `ConductorAPIClient`
      (`GET /api/v1/coding-chats/external?limit=`)
- [ ] 2.3 Add `Chat/ResumeExistingCore.swift`: load, harness filter, query, visible rows, the
      selection default, `resumeTarget` (open existing, create, pasted UUID with harness and
      folder) and the button text. A 404 becomes the D11 line (D6, D11)
- [ ] 2.4 Add `Chat/ImportedHistory.swift` with `markers(messages)` (D8). Add the resumed-id set to
      `CodingChatsCore` under `codingChat.resumed`, recorded when a create carries
      `resumeSessionId`, and pruned on load like `seenMarks` (D10)
- [ ] 2.5 Extend `ModelDecodingTests`, `ConductorAPIClientTests` and `CodingChatsCoreTests`, and add
      `ResumeExistingCoreTests` and `ImportedHistoryTests`, for the TCs of phase 2
<!-- opsx:tdd:2.5:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter 'ModelDecodingTests|ConductorAPIClientTests|CodingChatsCoreTests|ResumeExistingCoreTests|ImportedHistoryTests'
  - **Expected Output**: Exit 0. Every new or extended test passes and failed before the change.
  - **Validation**: Zero failed tests. The PR states the count of new test functions and added source lines.
  - **Test Cases (behaviours to cover):**
    - TC1: decode a /api/v1/coding-chats/external body with a full row, a row with cwd null and coding_chat_id set, and a row with a malformed updated_at → two sessions decoded with in_herdr and coding_chat_id; the malformed row dropped, the list kept
    - TC2: decode a coding chat view whose messages carry imported true on a user and an assistant row, plus a row with no imported key → imported true, true, false (extend testDecodesCodingChatViewFromMergedServerFixture)
    - TC3: createCodingChat with CodingChatCreate(harness: .codex, cwd: "/srv/x", resumeSessionId: <uuid>) and with no resumeSessionId → first body has harness, cwd and resume_session_id and no mode, repo_id or worktree keys; second body has no resume_session_id key
    - TC4: externalCodingSessions(limit: 200) on the mock transport → GET /api/v1/coding-chats/external?limit=200 and the decoded sessions returned in served order
    - TC5: ResumeExistingCore after load with 4 sessions, then harnessFilter codex, then query matching a title substring, a session-id prefix, and a cwd folder name → visible narrows to the matching rows; the first visible row is selected after load and after a filter change that hides the selection
    - TC6: resumeTarget for a selected row with coding_chat_id, a selected row without it, a selected row with cwd null → .openExisting(chatId); .create with harness, cwd and resumeSessionId from the row; nil (button disabled)
    - TC7: pasted query with no visible row: (a) a UUID with filter all, (b) a UUID with filter claude and no folder, (c) a UUID with filter claude and folder /srv/x, (d) a non-UUID → (a) nil, (b) nil, (c) .create(claude, /srv/x, uuid) with button text Resume ID "<first 14 chars>", (d) nil
    - TC8: ResumeExistingCore.load when the server answers 404, and when it answers 500 → state.error is "This server cannot list host sessions yet."; then the server's error text
    - TC9: ImportedHistory.markers over [imported u, imported a, live u, live a], [imported u, imported a], [live u, live a], [] → (0, 2, 2), (0, 2, nil), (nil, 0, nil), (nil, 0, nil)
    - TC10: CodingChatsCore.create with a resumeSessionId, then a new core on the same preferences, then a load that no longer lists the chat → the created id is in resumedIDs; still there for the new core; pruned after that load; a create with no resumeSessionId adds nothing
<!-- opsx:tdd:2.5:end -->

## 3. Terminals UI

<!-- opsx:phase-summary:3:begin -->
**Goal**: Show the board's Terminals screen and the herdr attach header.
**Input**: Phase 1
**Output**: Sectioned Terminals list, pills, badges, switcher counts and a herdr terminal header
**Validation**: CI simulator build green (task 5.3)
<!-- opsx:phase-summary:3:end -->


- [ ] 3.1 Add the board tint tokens to `App/Theme.swift` (Visual Delta a). Add `App/Chips.swift`
      with `FilterPill` and `SourceBadge`. Add the optional `count` to `SegmentedSwitcher`, and pass
      the chat and terminal counts from `CodingTabView` (D5)
- [ ] 3.2 Rework `SessionInboxView`: a `Conductor` card and a `Discovered on Host` card with pills,
      badges, the expandable herdr workspace sub-list, `Attach` and `Focus`, and a ↻ toolbar
      refresh. Keep swipe-to-stop and the empty state for conductor rows (D3, D4)
- [ ] 3.3 Add `sourceBadge` to `TerminalRoute`. Set the herdr titles and show the badge in
      `TerminalScreen`'s navigation bar (D9)

## 4. Chats and resume UI

<!-- opsx:phase-summary:4:begin -->
**Goal**: Show the board's Resume Existing sheet and resumed thread.
**Input**: Phase 2
**Output**: Chats strip, Coding Chat sheet with New | Existing, Existing view, thread dividers and subtitle
**Validation**: CI simulator build green (task 5.3)
<!-- opsx:phase-summary:4:end -->


- [ ] 4.1 In `CodingChatsView`, add the `＋ New Chat | ↺ Resume Existing` strip and the `resumed`
      badge. Pass the resumed-id set through `CodingChatsModel` (D7, D10)
- [ ] 4.2 Refactor `NewCodingChatSheet` into the `Coding Chat` sheet: `initialMode`, the
      `New | Existing` switcher, the footer button, and the New Form unchanged (D7)
- [ ] 4.3 Add `App/Coding/ResumeExistingModel.swift` (an `ObservableObject` around
      `ResumeExistingCore`) and `App/Coding/ResumeExistingView.swift` (search field, pills, pick
      rows with badges, pasted-id folder field, inline errors). On resume, open the existing chat or
      create one, then open the thread (D6, D7, D11)
- [ ] 4.4 In `CodingChatThreadView`, draw the two history dividers from `ImportedHistory.markers`,
      and add the `.principal` title and subtitle for a resumed chat (D8)

## 5. Evidence and documents

<!-- opsx:phase-summary:5:begin -->
**Goal**: Commit the board, extend the screenshots and prove the screens against the board.
**Input**: Phases 1-4 pushed
**Output**: Board copy, AGENTS.md, 21 screenshots, ## UI evidence in the pull request
**Validation**: CI run green with 21 screenshots; ## UI evidence in the PR body
<!-- opsx:phase-summary:5:end -->


- [ ] 5.1 Copy `docs/design/ios-discovery-and-resume.html` byte for byte from
      `origin/docs/ios-discovery-and-resume-board` (`a807e58`). Update AGENTS.md: 21 PNG files,
      and list the new board next to `ios-ux-overhaul.html`
<!-- opsx:tdd:5.1:begin -->
  - **Input**: git fetch origin docs/ios-discovery-and-resume-board && git show a807e58:docs/design/ios-discovery-and-resume.html | cmp - docs/design/ios-discovery-and-resume.html
  - **Expected Output**: cmp prints nothing and exits 0; AGENTS.md names 21 PNG files and both boards
  - **Validation**: cmp exit 0; grep -n '21 named PNG' AGENTS.md finds one line
<!-- opsx:tdd:5.1:end -->
- [ ] 5.2 Extend `App/UIFixtures.swift` with the D12 herdr and tmux sessions, `chat-resumed` and
      the external coding sessions. Extend `ScreenshotTests.captureScreens` with
      `code-sheet-existing` and `coding-thread-resumed`, and assert that `herdr` and `tmux` rows
      are on `code-terminals`. Update `ci.yml`'s screen list and the `of 21` text (D12, R5)
- [ ] 5.3 Push, and read the `macos-15` CI run on the head: the ConductorCore tests, the simulator
      build and 21 screenshots. Fix compile errors that show only in CI (R1)
<!-- opsx:tdd:5.3:begin -->
  - **Input**: gh run list --branch <feature branch> --limit 1, then gh run view <run-id> --log-failed
  - **Expected Output**: Run conclusion success: Run ConductorCore tests, Build iOS simulator app and Run Simulator screenshot tests all green; the log says Screenshots written: 21 of 21
  - **Validation**: gh run view <run-id> --json conclusion reports success, and the ios-simulator-screenshots artifact has 21 PNG files
<!-- opsx:tdd:5.3:end -->
- [ ] 5.4 Download `ios-simulator-screenshots` for the green head. Render the board at 390x844 in
      `notion-light` and `catppuccin-frappe`. Compare `code-terminals`, `code-sheet-existing` and
      `coding-thread-resumed` with board screens 1–3, and the terminal header with screen 4. Fix
      every mismatch this change owns. Write `## UI evidence` in the pull request body: the
      artifact link, each screen checked, and each kept difference with its reason (D7 New body,
      D9 keybar, D10 resumed-badge scope)
<!-- opsx:tdd:5.4:begin -->
  - **Input**: gh run download <run-id> -n ios-simulator-screenshots, and docs/design/ios-discovery-and-resume.html rendered at 390x844 with Light and Frappé
  - **Expected Output**: Each of code-terminals, code-sheet-existing, coding-thread-resumed (both themes) matches its board screen, or its difference is listed with a reason
  - **Validation**: The pull request body has a ## UI evidence section with the artifact link, the six files checked, and the kept differences D7, D9 and D10
<!-- opsx:tdd:5.4:end -->

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-29
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 5 task(s)
- 16 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
