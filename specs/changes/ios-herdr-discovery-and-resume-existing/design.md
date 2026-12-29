# Design: ios-herdr-discovery-and-resume-existing (HARN-4950)

## Context

Evidence is read at `conductor-ios` `origin/main @ 0a447f5` and `agentic-conductor`
`origin/main @ 5e56f6bdd`. All three blockers are done: HARN-4911 (themes and the 5-tab Code view),
HARN-4946 (herdr terminals) and HARN-4948 (external coding sessions and resume).

**Approved board.** `docs/design/ios-discovery-and-resume.html`, operator-approved on 2026-12-28.
It is on branch `docs/ios-discovery-and-resume-board`. The ticket names commit `37a28e3`. The
branch head `a807e58` changes only two sample strings: the hostname (`dev-devmachine` →
`build-host`) and an IP in the fake terminal text (→ RFC 5737). The board is not on `main` yet.
This change copies the `a807e58` file byte for byte, as HARN-4911 did for its board (AGENTS.md:
"a byte-exact copy of the board from the approved board branch"). The board has four screens:
(1) Terminals with herdr and tmux, (2) Chats with the Resume Existing sheet, (3) the resumed thread,
(4) an attached herdr PTY. It is HTML only and has no PNG. The Visual Delta below comes from its CSS
and markup.

**Server contracts (read only).**

- `GET /api/v1/terminals/external` → `{"sessions": [ExternalSession]}`. `ExternalSession`
  (`hosts/terminal_models.py:189`) adds `source: "tmux"|"herdr" = "tmux"`,
  `workspaces: [HerdrWorkspace] = []` and `agent_count: int|null`. `HerdrWorkspace` (`:175`) has
  `workspace_id`, `number`, `label`, `focused`, `tab_count`, `pane_count`, `agent_count`,
  `agent_status` (`idle|working|blocked|done|unknown`) and `agents: [HerdrAgent]`. `HerdrAgent` has
  `pane_id`, `name`, `agent` and `agent_status`. For a herdr row, hostd sets
  `windows = len(workspaces)` and `attached_clients = 0`, and leaves `agent_state` null
  (`hostd/terminals.py:829`).
- Terminal WebSocket `GET /api/v1/terminals/external/{name}/ws` (`server/terminal_ws.py:493`) takes
  `?source=herdr` (`:160`) and an optional `?workspace_id=` that needs `source=herdr` (`:170`).
  The app does not need `POST /attach-external`: today it opens the WebSocket directly
  (`ConductorAPIClient.swift:363-391`).
- `GET /api/v1/coding-chats/external?limit=` (`server/coding_chats.py:550`) →
  `{"sessions": [{session_id, harness: claude|codex|agy, title, cwd|null, updated_at, in_herdr,
  coding_chat_id|null}]}`. `coding_chat_id` names an open chat that is already bound to the
  session (`:573`).
- `POST /api/v1/coding-chats` with `resume_session_id: UUID` (`:184`). This needs `cwd`, and forbids
  `repo_id` and `worktree=true` (`_shape_create`, `:200`). It answers 422 `session_not_found` or
  `session_cwd_mismatch` (`:472`, `:478`). The body forbids unknown fields. The label defaults to
  the session title. The imported turns are stored with `"imported": true` (`chat/coding.py:869`,
  `:875`).

**Deployment note (not a blocker).** The running daemon build `7f3d993b9721` does not include
HARN-4946 or HARN-4948 yet. The build and its tests use fixtures and unit tests only, so they need
no live server. The app must still behave on an older server (D11).

**Current iOS state.** `SessionInboxView` shows one priority-sorted list of conductor and external
rows, each in its own card (`App/Terminals/SessionInboxView.swift`).
`ExternalTerminal` has no `source` (`Models/TerminalModels.swift:150`). `TerminalTarget.external`
carries only a name. `NewCodingChatSheet` is a Form with a toolbar `Start`.
`CodingChatCreate` has no `resume_session_id`. `CodingMessage` drops `imported`.

**Render recipe.** `UITests/ScreenshotTests.swift` runs in CI (`ci.yml` "Run Simulator screenshot
tests") and uploads the `ios-simulator-screenshots` artifact. The build hosts (devmachine,
macbookpro-13) run Linux, so the app and UI tests compile only in CI on `macos-15`. ConductorCore
tests run locally with
`docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build`
(the same command the HARN-4911 change used).

## Goals / Non-Goals

**Goals:**

- Board screens 1–3 at full fidelity, and screen 4's header and badge (D9).
- Every parse, filter, count, sort, text and request-shape rule is in ConductorCore, with unit
  tests.
- 21 Simulator screenshots in `notion-light` and `catppuccin-frappe`.

**Non-Goals:**

- Changing the server. Calling `POST /attach-external`.
- Changing the New-mode form body (harness, workspace, mode, model, label). HARN-4953 reworks it.
  Here it only moves under the `New | Existing` switcher (D7).
- A herdr action other than attach and workspace focus. The board has none.

## Decisions

**D1 [planner-decided, H3] — Extend the existing models, do not add parallel ones.**
Add `source: ExternalTerminalSource` (`.tmux` | `.herdr` | `.unknown(String)`, decoded leniently
with a default of `.tmux`), `workspaces: [HerdrWorkspace]` (lossy array, default `[]`) and
`agentCount: Int?` to `ExternalTerminal`. Add `HerdrWorkspace`, `HerdrAgent` and
`HerdrAgentStatus` (`idle|working|blocked|done|unknown(String)`) to `Models/TerminalModels.swift`.
This follows the file's existing `decodeIfPresent … ?? default` pattern (`TerminalModels.swift:195`)
and `LossyArray.swift`. Rejected: a separate `HerdrSession` type and endpoint wrapper. It would
split one server list into two client paths. Rejected: strict decoding of `source`. A future value
would then drop the whole list.

**D2 [planner-decided, H3] — `TerminalTarget.external` gains a source and a workspace.**
`case external(name: String, source: ExternalTerminalSource = .tmux, workspaceId: String? = nil)`.
`terminalStreamRequest` adds `&source=herdr` for herdr, and `&workspace_id=<percent-encoded>` when
a workspace is given. For tmux it adds neither, so the query is the same as today. `InboxSession.id`
becomes `external:<source>:<name>`, so a herdr session and a tmux session with the same name stay
apart. The route id (`TerminalRoute.id` is the target) then differs for each workspace.
Rejected: a new `.herdr` case. Every `switch` would gain a branch, and the WebSocket path is the
same. Associated-value defaults keep the existing `.external(name:)` call sites and tests compiling.

**D3 [planner-decided, H3] — Terminals layout: two sections in grouped cards.**
Following the board: a `CONDUCTOR` section label, then one card of rows with 1 pt row dividers
(`.card` / `.row`). Then a `DISCOVERED ON HOST` label with the filter pills on the same line, then one
card. The conductor rows keep today's priority sort (`SessionInboxSorter`). The discovered rows sort
herdr first, then tmux, each in the existing priority and activity order (the board lists herdr
first). The pure logic lives in a new `Inbox/DiscoveredSessions.swift`:
- `ExternalFilter` (`all|herdr|tmux`), `counts(sessions)`, `filter(_:)` and `ordered(_:)`.
- `rollupStatus(session)` for a herdr row: `blocked` > `working` > `done` > `idle` > `unknown` over
  its workspaces. The dot colours are: working → primary with a ring, done → success, blocked →
  warning, idle and unknown → muted at 55 %. A tmux row keeps today's agent-state colour.
- `metaText`. herdr session: `"<n> workspace(s) · <m> agents"` when `agent_count > 0`, otherwise
  `"<n> workspace(s) · <rolled status>"`. herdr workspace: `"<tab_count> tabs"`, or
  `"<agent_count> agents"` when `agent_count > 1`, then `" · <first agent kind> <status>"` when it
  has an agent. tmux: `"<pane_command> · <windows> win · <attached> attached"`.
The filter state lives in the view (`@State`). It resets to `All` on a new launch.

**D4 [planner-decided, H3] — A herdr row expands; Attach and Focus open the PTY.**
Tapping the body of a herdr row with one or more workspaces toggles its sub-list. A row with two or
more workspaces starts expanded, as on the board. A row with one starts collapsed. `Attach` on the
row opens `.external(name, .herdr, nil)`. `Focus` on a workspace row opens
`.external(name, .herdr, workspace_id)`. A tmux `Attach` opens `.external(name, .tmux, nil)`. A herdr
`Attach` is a primary-filled button, and a tmux `Attach` is outlined, as on the board. A conductor
row keeps its `Open` behaviour. The initial mode stays `attachedClients > 0 ? .peek : .fit`, so a
herdr session is `.fit`.

**D5 [planner-decided, H3] — `SegmentedSwitcher` gets an optional count.**
Add `count: ((Option) -> Int?)? = nil`. When it returns a number, a mono pill follows the title.
It is accent-filled and muted, or primary-tinted on the active segment (board `.seg-count`). The
Code tab passes the open chat count and the terminal count (conductor + discovered). Runs and the
sheet pass nothing, so their look does not change. This extends one shared primitive in the same
repo, per the Headless rule "Not H7 (decide as A2)". The terminal count needs `SessionInboxModel`
to be reachable from `CodingTabView`, and it already is (`CodingTabView.swift:23`).

**D6 [planner-decided, H3] — The resume-existing logic is in a ConductorCore core.**
New `Chat/ResumeExistingCore.swift` (`@MainActor`, the same shape as `CodingChatsCore`: a `State`,
`onChange` and an injected `ConductorAPIClient`). It holds:
- `load()`: `GET /coding-chats/external?limit=200`, newest first as served.
- `harnessFilter` (`all|agy|codex|claude`) and `query`. `visible` matches the filter, and a
  case-insensitive substring of the title, session id or the last folder of `cwd`.
- `selection`: a session id. The first visible row is selected after a load, as on the board.
- `resumeTarget`, one of three cases:
  1. `.openExisting(chatId)` when the selected session has a `coding_chat_id`.
  2. `.create(CodingChatCreate)` with `harness`, `cwd` and `resumeSessionId` from the selected row.
  3. `.pastedId` when no row is visible and `query` is a UUID. It then needs a harness (filter
     not `All`) and an absolute folder. Otherwise the target is nil and the button is disabled.
- The button text: `Resume in Coding Chat`, or `Resume ID "<first 14 chars>"` for a pasted id
  (board JS `filterSessions`).
`CodingChatCreate` gains `resumeSessionId` (`resume_session_id`, encoded only when set). A resume
sends no `mode`, `repo_id` or `worktree`, because the server forbids them or defaults them
(`coding_chats.py:200`). A listed row with a null `cwd` cannot be resumed. Its row shows
`no folder` and the button is disabled.

**D7 [planner-decided, H3] — Sheet: `Coding Chat` with `New | Existing`.**
`NewCodingChatSheet` takes an `initialMode` (`.new` or `.existing`). It shows the
`SegmentedSwitcher` under an inline title `Coding Chat`, on `--popover`. A full-width primary
footer button on `--sidebar` replaces the toolbar `Start`. It reads `Start New Coding Chat` in New
mode, and D6's text in Existing mode. The `Cancel` toolbar item stays. The New body is today's
Form, unchanged. The Existing body is a new `App/Coding/ResumeExistingView.swift`: a mono 36 pt
search field (`.input-box`), a row of 26 pt pills, and a card of pick rows. Each pick row has a
radio, the title, a harness badge, an amber `in herdr` badge when `in_herdr` is true, and the meta
`<short id> · <folder> · <age>`. The short id is the first 8 characters. The age uses
`AgeFormatter`. For a pasted id with no visible row, the view shows a folder field under the list.
An entry with `coding_chat_id` shows an `open` badge, and resuming it opens that chat. Entry
points: the Chats `＋ New Chat` and `↺ Resume Existing` strip opens New or Existing, and the
toolbar compose button opens New.

**D8 [planner-decided, H3] — The resumed thread shows history dividers.**
`CodingMessage` decodes `imported` (lenient bool, default false). New
`Chat/ImportedHistory.swift` has `ImportedHistory.markers(messages) -> (importedStart: Int?,
importedCount: Int, resumedAt: Int?)`. The first divider goes before the first imported message:
`Imported external history · N messages`. The second goes before the first non-imported message
after the imported run: `Resumed in Conductor Coding Chat`, shown only when such a message exists.
`CodingChatThreadView` draws the board's `.history-divider`: mono 10.5 pt muted text between two
1 pt border rules. The thread title line gets a mono subtitle `<harness> · external <short id> ·
<folder>` when the chat has imported messages and a `session_id`. It uses a `.principal` toolbar
item, as the board `nav-title`/`nav-sub` pair does. Other chats keep the plain title.

**D9 [planner-decided, H3] — The attached herdr PTY reuses `TerminalScreen`.**
The board's screen 4 is today's `TerminalScreen` and keybar. This change sets the title to
`herdr · <name>`, or `herdr · <name>/<workspace label>` for Focus. It also adds a trailing source
badge (`herdr` or `tmux`) to the navigation bar for external routes. `TerminalRoute` gains
`sourceBadge: ExternalTerminalSource?`. Kept difference: the board's mock keybar
(`Ctrl+C Tab Esc ↑ ↓ Detach`) is not rebuilt. The keybar from HARN-4700 stays, and leaving the
screen detaches it.

**D10 [planner-decided, H3] — A `resumed` badge from a stored set.**
The list summary has no resumed flag. The app stores the ids of the chats it created with
`resume_session_id` under the `codingChat.resumed` key in `PreferenceStore`. It prunes them to the
listed ids on each load, as `seenMarks` does (`CodingChatsCore.swift:228-242`). A row with a stored
id shows a primary-tinted `resumed` badge in place of its harness badge, as on the board. Rejected:
loading the external list on every Chats poll to cross-check `coding_chat_id`. That costs a hostd
scan on each poll. Known limit: a chat resumed from the web or another phone shows no badge.

**D11 [planner-decided, H3] — An older server degrades quietly.**
A 404 from `/coding-chats/external` shows the inline line `This server cannot list host sessions
yet.` in Existing mode. The pasted-id path still shows. A 422 from the create call shows the
server's reason through `conductorErrorMessage`, which covers `session_not_found`,
`session_cwd_mismatch` and the unknown-field refusal from an old server. An external list with no
`source` field decodes as tmux (D1).

**D12 [planner-decided, H3] — Screenshots: two new screens per theme, 21 in total.**
`UIFixtures` adds:
- two herdr sessions (`default` with 3 workspaces and agents; `mosh-trial` with 1) and two tmux
  sessions, all served at `/api/v1/terminals/external`;
- a third chat `chat-resumed` ("Debug Conductor chat session 3", with a `session_id` and imported
  messages plus one live turn) at `/api/v1/coding-chats/chat-resumed`;
- four external sessions at `/api/v1/coding-chats/external`.
The fixture transport matches on the path only. Query strings do not matter, and no POST is
needed, because the resumed screenshot opens the fixture chat from the list. The new captures are
`code-sheet-existing` (Chats → `Resume Existing`) and `coding-thread-resumed`. The `code-terminals`
capture now shows the discovered list. `ci.yml`'s screen list and the `of 17` text become 21.
AGENTS.md's "17 named PNG files" becomes 21, and the new board is listed.

## Visual Delta

Board: `docs/design/ios-discovery-and-resume.html` (copied in this change). The pages it changes are
Code → Terminals, Code → Chats, the Coding Chat sheet, the Coding Chat thread and the attached
terminal header.

(a) **Surface elevation.** Navigation, switcher strip, status and tab bars use `--sidebar`
(`Theme.sidebar`). The page canvas uses `--bg` (`Theme.background`). Section cards and rows use
`--card`, with a 1 pt `--border` and 8 pt radius (`Theme.panelCornerRadius`). The herdr workspace
sub-list uses `bg` mixed 65 % with `card`. Add tokens to `App/Theme.swift` with the existing
`palette.x.mixed(with:ratio:)` pattern (`Theme.swift:25-37`): `subListBackground`, `pillActive*`
and the tinted badge fills and borders. The sheet uses `--popover`, and its footer uses `--sidebar`. The search
field and outlined buttons use `--bg`. Cards are not flattened into the page.

(b) **Shared primitives and heights.** `SegmentedSwitcher` (34 pt track, 30 pt segments) is reused
for Code and for the sheet's `New | Existing`. Pills are 26 pt with the pill radius. Active: primary
16 % over card, border primary 45 %, primary text. Badges are mono 10 pt pills. herdr is
primary-tinted, tmux success-tinted, `in herdr` warning-tinted, and the harness badge neutral.
Action buttons are 28 pt (`Attach`, `Open`) and 24 pt (`Focus`). The strip buttons are 36 pt and the
footer button 40 pt. Every tap target is still ≥ 44 pt through `contentShape` and a frame, as
`SegmentedSwitcher` does today. All colours are `Theme.*` tokens (AGENTS.md).

(c) **Legacy visuals replaced.** On Terminals, the per-row separate cards and the `external ·
N windows` meta give way to grouped cards and the D3 meta. The right-aligned state text on
discovered rows gives way to the badge and action button. Conductor rows keep their state text in
the meta line (`<repo> · <state>`). In the New sheet, the toolbar `Start` gives way to the footer
button. The `square.and.pencil` toolbar item on Chats stays as a shortcut to New.

**Ownership.** All four board regions are in this task. Screen 4's keybar is a kept difference
(D9). The board's New-mode body (harness pills and a repo card) is a kept difference (D7): HARN-4953
owns the New form rework, and this change keeps today's Form.

## Reuse

Search terms: `ExternalTerminal`, `externalTerminals`, `TerminalTarget`, `terminalStreamRequest`,
`SegmentedSwitcher`, `CodingChatCreate`, `CodingMessage`, `seenKey`, `PreferenceStore`, `pill`,
`Badge`, `AgeFormatter`, `InlineErrorLine`, `herdr`, `resume` (in `App/` and `Packages/`).

- `ExternalTerminal`, `TerminalTarget`, `ConductorAPIClient.terminalStreamRequest`,
  `externalTerminals`: **extended** (D1, D2).
- `InboxSession` / `SessionInboxSorter`: **extended**. The id gains the source, and the conductor
  sort is reused for both sections (D3).
- `SessionInboxCore` / `SessionInboxModel`: **left as-is**. They already fetch both lists. The view
  splits `sessions` by `source`.
- `SegmentedSwitcher`: **extended** with an optional count (D5).
- `CodingChatCreate`, `CodingMessage`: **extended** (D6, D8).
- `CodingChatsCore`: **extended** with the resumed-id set (D10). `create` is reused for the resume
  POST.
- `NewCodingChatSheet`: **refactored** to host the switcher and footer (D7).
- `TerminalScreen` / `TerminalRoute`: **extended** with a badge (D9).
- `Theme` mixed tokens (`userBubbleBackground` and the others): **extended** with the board's tints.
- `AgeFormatter`, `InlineErrorLine`, `conductorErrorMessage`, `LossyArray`, lenient decoding
  helpers: **reused**.
- Pill and badge views: none exist in `App/`, which uses `Text` with inline styling. A new
  `App/Chips.swift` adds `FilterPill` and `SourceBadge`. The Terminals list and the Existing view
  both use them (sibling views, same repo: one shared primitive, A2).

## Browser behaviour

Native SwiftUI app. No browser-behaviour decision is made, so the `modern-web-guidance` skill does
not apply.

## Tests

Unit tests only, in ConductorCore. An existing test is extended where one exists:
`ModelDecodingTests` (source, workspaces, imported, external coding sessions),
`ConductorAPIClientTests` (WebSocket query, external list path, resume body),
`SessionInboxSorterTests` (id with source), `CodingChatsCoreTests` (resumed set). New:
`DiscoveredSessionsTests`, `ResumeExistingCoreTests` and `ImportedHistoryTests`. No integration
test: nothing here lives in wiring that a unit test cannot reach. App views are checked by the CI
screenshot run.

## Risks / Trade-offs

- **R1** The app and UI tests cannot compile on the Linux build hosts → push early and read the
  `macos-15` CI result. Keep the view code free of new SDK APIs beyond iOS 17.
- **R2** The default on the `TerminalTarget.external` associated values could hide a call site
  that should pass a source → `InboxSession.target` and the Terminals view pass the source
  explicitly. A unit test checks a herdr session's target and WebSocket URL.
- **R3** A pasted id with the wrong folder answers 422 `session_cwd_mismatch` → the server's
  reason is shown inline, and the sheet stays open with the input kept.
- **R4** HARN-4953 (unstarted) also edits `NewCodingChatSheet` and the thread view → it reads none
  of this change's output, so there is no dependency. The later of the two rebases. The New body
  is left alone here, which keeps the merge small.
- **R5** Screenshot flake when the sheet is opened by a strip button → the test waits for the
  `Existing` segment's selected trait and for a fixture title before it captures.
