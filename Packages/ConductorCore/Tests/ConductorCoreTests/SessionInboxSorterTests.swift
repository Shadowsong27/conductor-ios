import XCTest
import ConductorCore

final class SessionInboxSorterTests: XCTestCase {
    private func date(_ iso: String) -> Date {
        ConductorJSON.parseDate(iso) ?? Date(timeIntervalSince1970: 0)
    }

    private func conductor(
        id: String,
        status: SessionStatus = .running,
        agentState: AgentState,
        createdAt: String = "2026-01-01T00:00:00Z",
        lastActivity: String? = nil
    ) -> TerminalRecord {
        TerminalRecord(
            id: id,
            tmuxSession: "conductor-\(id)",
            label: nil,
            preset: .claude,
            cwd: "/srv/fixture",
            worktreePath: nil,
            repoID: nil,
            createdAt: date(createdAt),
            external: false,
            status: status,
            exitStatus: nil,
            attachedClients: 0,
            agentState: agentState,
            paneCommand: nil,
            lastActivityAt: lastActivity.map(date),
            attentionReason: nil
        )
    }

    private func external(
        name: String,
        agentState: AgentState,
        createdAt: String = "2026-01-01T00:00:00Z",
        lastActivity: String? = nil,
        source: ExternalTerminalSource = .tmux
    ) -> ExternalTerminal {
        ExternalTerminal(
            name: name,
            createdAt: date(createdAt),
            windows: 1,
            attachedClients: 0,
            agentState: agentState,
            paneCommand: nil,
            lastActivityAt: lastActivity.map(date),
            attentionReason: nil,
            source: source
        )
    }

    func testSortsMixedSessionsByAttentionRankWithExitedLast() {
        let sessions = SessionInboxSorter.sort(
            conductor: [
                conductor(id: "11111111", agentState: .unknown),
                conductor(id: "22222222", status: .exited, agentState: .needsYou),
                conductor(id: "33333333", agentState: .shell),
                conductor(id: "44444444", agentState: .idle),
            ],
            external: [
                external(name: "needs-you-external", agentState: .needsYou),
                external(name: "working-external", agentState: .working),
            ]
        )
        XCTAssertEqual(
            sessions.map(\.id),
            [
                "external:tmux:needs-you-external",
                "external:tmux:working-external",
                "conductor:44444444",
                "conductor:33333333",
                "conductor:11111111",
                "conductor:22222222",
            ]
        )
    }

    func testSortsEqualRankByNewestActivityThenIDAndIsStableWhenReversed() {
        let sessions = SessionInboxSorter.sort(
            conductor: [
                conductor(
                    id: "bbbbbbbb",
                    agentState: .working,
                    createdAt: "2026-01-01T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                ),
                conductor(
                    id: "cccccccc",
                    agentState: .working,
                    createdAt: "2026-01-03T00:00:00Z",
                    lastActivity: nil
                ),
                conductor(
                    id: "aaaaaaaa",
                    agentState: .working,
                    createdAt: "2026-01-04T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                ),
            ],
            external: [
                external(
                    name: "dddddddd",
                    agentState: .working,
                    createdAt: "2026-01-01T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                )
            ]
        )
        XCTAssertEqual(
            sessions.map(\.id),
            [
                "conductor:cccccccc",
                "conductor:aaaaaaaa",
                "conductor:bbbbbbbb",
                "external:tmux:dddddddd",
            ]
        )

        let reversed = SessionInboxSorter.sort(
            conductor: [
                conductor(
                    id: "aaaaaaaa",
                    agentState: .working,
                    createdAt: "2026-01-04T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                ),
                conductor(
                    id: "cccccccc",
                    agentState: .working,
                    createdAt: "2026-01-03T00:00:00Z",
                    lastActivity: nil
                ),
                conductor(
                    id: "bbbbbbbb",
                    agentState: .working,
                    createdAt: "2026-01-01T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                ),
            ],
            external: [
                external(
                    name: "dddddddd",
                    agentState: .working,
                    createdAt: "2026-01-01T00:00:00Z",
                    lastActivity: "2026-01-02T00:00:00Z"
                )
            ]
        )
        XCTAssertEqual(reversed.map(\.id), sessions.map(\.id))
    }

    func testHerdrAndTmuxSessionsWithTheSameNameHaveDistinctIDsAndTargets() {
        let herdr = InboxSession(
            external: external(name: "main", agentState: .working, source: .herdr)
        )
        let tmux = InboxSession(
            external: external(name: "main", agentState: .working, source: .tmux)
        )

        XCTAssertEqual(herdr.id, "external:herdr:main")
        XCTAssertEqual(tmux.id, "external:tmux:main")
        XCTAssertNotEqual(herdr.id, tmux.id)
        XCTAssertEqual(herdr.target, .external(name: "main", source: .herdr))
        XCTAssertEqual(tmux.target, .external(name: "main", source: .tmux))
    }
}
