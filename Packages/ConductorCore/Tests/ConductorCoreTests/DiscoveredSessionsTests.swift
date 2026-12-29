import XCTest
import ConductorCore

final class DiscoveredSessionsTests: XCTestCase {
    private func date(_ iso: String) -> Date {
        ConductorJSON.parseDate(iso) ?? Date(timeIntervalSince1970: 0)
    }

    private func terminal(
        name: String,
        source: ExternalTerminalSource,
        agentState: AgentState = .unknown,
        createdAt: String = "2026-01-01T00:00:00Z",
        lastActivity: String? = nil,
        paneCommand: String? = nil,
        windows: Int = 1,
        attachedClients: Int = 0,
        workspaces: [HerdrWorkspace] = [],
        agentCount: Int? = nil
    ) -> ExternalTerminal {
        ExternalTerminal(
            name: name,
            createdAt: date(createdAt),
            windows: windows,
            attachedClients: attachedClients,
            agentState: agentState,
            paneCommand: paneCommand,
            lastActivityAt: lastActivity.map(date),
            attentionReason: nil,
            source: source,
            workspaces: workspaces,
            agentCount: agentCount
        )
    }

    private func workspace(
        id: String = "w",
        status: HerdrAgentStatus,
        tabCount: Int = 1,
        agentCount: Int? = nil,
        agents: [HerdrAgent] = []
    ) -> HerdrWorkspace {
        HerdrWorkspace(
            workspaceId: id,
            label: id,
            tabCount: tabCount,
            agentCount: agentCount,
            agentStatus: status,
            agents: agents
        )
    }

    func testCountsFilterAndOrderPutHerdrBeforeTmuxAndKeepPriorityWithinSource() {
        let herdrWorking = InboxSession(
            external: terminal(
                name: "herdr-working",
                source: .herdr,
                agentState: .working,
                createdAt: "2026-01-02T00:00:00Z"
            )
        )
        let herdrNeedsYou = InboxSession(
            external: terminal(
                name: "herdr-needs-you",
                source: .herdr,
                agentState: .needsYou,
                createdAt: "2026-01-01T00:00:00Z"
            )
        )
        let tmuxNeedsYou = InboxSession(
            external: terminal(
                name: "tmux-needs-you",
                source: .tmux,
                agentState: .needsYou,
                createdAt: "2026-01-03T00:00:00Z"
            )
        )
        let tmuxWorking = InboxSession(
            external: terminal(
                name: "tmux-working",
                source: .tmux,
                agentState: .working,
                createdAt: "2026-01-02T00:00:00Z"
            )
        )
        let sessions = [tmuxWorking, herdrWorking, tmuxNeedsYou, herdrNeedsYou]

        let counts = DiscoveredSessions.counts(sessions)
        XCTAssertEqual(counts.all, 4)
        XCTAssertEqual(counts.herdr, 2)
        XCTAssertEqual(counts.tmux, 2)
        XCTAssertEqual(counts[.all], 4)
        XCTAssertEqual(counts[.herdr], 2)
        XCTAssertEqual(counts[.tmux], 2)

        XCTAssertEqual(
            DiscoveredSessions.filter(sessions, .all).map(\.id).sorted(),
            sessions.map(\.id).sorted()
        )
        let herdrOnly = DiscoveredSessions.filter(sessions, .herdr)
        XCTAssertEqual(Set(herdrOnly.map(\.id)), ["external:herdr:herdr-working", "external:herdr:herdr-needs-you"])
        let tmuxOnly = DiscoveredSessions.filter(sessions, .tmux)
        XCTAssertEqual(Set(tmuxOnly.map(\.id)), ["external:tmux:tmux-working", "external:tmux:tmux-needs-you"])

        XCTAssertEqual(
            DiscoveredSessions.ordered(sessions).map(\.id),
            [
                "external:herdr:herdr-needs-you",
                "external:herdr:herdr-working",
                "external:tmux:tmux-needs-you",
                "external:tmux:tmux-working",
            ]
        )
    }

    func testRollupStatusPrefersBlockedThenWorkingDoneIdleAndUnknown() {
        let cases: [([HerdrAgentStatus], HerdrAgentStatus)] = [
            ([.blocked, .working], .blocked),
            ([.working, .done], .working),
            ([.done, .idle], .done),
            ([.idle], .idle),
            ([], .unknown("unknown")),
        ]
        for (statuses, expected) in cases {
            let workspaces = statuses.enumerated().map { index, status in
                workspace(id: "w-\(index)", status: status)
            }
            XCTAssertEqual(
                DiscoveredSessions.rollupStatus(workspaces: workspaces),
                expected,
                "statuses \(statuses)"
            )
        }

        let session = InboxSession(
            external: terminal(
                name: "default",
                source: .herdr,
                workspaces: [
                    workspace(id: "w-1", status: .done),
                    workspace(id: "w-2", status: .blocked),
                ]
            )
        )
        XCTAssertEqual(DiscoveredSessions.rollupStatus(session), .blocked)
    }

    func testMetaTextForHerdrSessionsWorkspacesAndTmux() {
        let herdrMany = InboxSession(
            external: terminal(
                name: "default",
                source: .herdr,
                workspaces: [
                    workspace(id: "a", status: .done),
                    workspace(id: "b", status: .working),
                    workspace(id: "c", status: .idle),
                ],
                agentCount: 11
            )
        )
        XCTAssertEqual(DiscoveredSessions.metaText(herdrMany), "3 workspaces · 11 agents")

        let herdrOne = InboxSession(
            external: terminal(
                name: "mosh-trial",
                source: .herdr,
                workspaces: [workspace(id: "a", status: .idle)],
                agentCount: 0
            )
        )
        XCTAssertEqual(DiscoveredSessions.metaText(herdrOne), "1 workspace · idle")

        let workspaceWithOneAgent = workspace(
            id: "agentic-conductor",
            status: .done,
            tabCount: 5,
            agentCount: 1,
            agents: [
                HerdrAgent(paneId: "p1", name: "lead", agent: "agy", agentStatus: .done)
            ]
        )
        XCTAssertEqual(
            DiscoveredSessions.metaText(workspaceWithOneAgent),
            "5 tabs · agy done"
        )

        let workspaceWithManyAgents = workspace(
            id: "hexline",
            status: .idle,
            tabCount: 2,
            agentCount: 4,
            agents: [
                HerdrAgent(paneId: "p1", name: "tests", agent: "codex", agentStatus: .idle)
            ]
        )
        XCTAssertEqual(
            DiscoveredSessions.metaText(workspaceWithManyAgents),
            "4 agents · codex idle"
        )

        let tmux = InboxSession(
            external: terminal(
                name: "hexline-delivery",
                source: .tmux,
                paneCommand: "python3",
                windows: 1,
                attachedClients: 0
            )
        )
        XCTAssertEqual(
            DiscoveredSessions.metaText(tmux),
            "python3 · 1 win · 0 attached"
        )
    }
}
