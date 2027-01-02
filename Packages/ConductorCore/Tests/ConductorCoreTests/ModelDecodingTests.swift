import XCTest
import ConductorCore

final class ModelDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try ConductorJSON.decoder().decode(type, from: Data(json.utf8))
    }

    func testDecodesFullMobileSummaryTerminalListAndExternalList() throws {
        let summary = try decode(MobileSummary.self, from: Fixtures.mobileSummaryJSON)

        XCTAssertEqual(summary.server.daemonVersion, "1.2.3-test")
        XCTAssertTrue(summary.server.authRequired)
        XCTAssertTrue(summary.server.chatEngineConnected)
        XCTAssertEqual(summary.server.chatEngineName, "test-engine")

        XCTAssertEqual(summary.counts.deskWaiting, 2)
        XCTAssertEqual(summary.counts.runningRuns, 3)
        XCTAssertEqual(summary.counts.terminalsRunning, 4)
        XCTAssertEqual(summary.counts.terminalsNeedsYou, 1)
        XCTAssertEqual(summary.counts.terminalsWorking, 2)

        XCTAssertEqual(summary.deskPreview.count, 2)
        let firstDecision = summary.deskPreview[0]
        XCTAssertEqual(firstDecision.id, "decision-1")
        XCTAssertEqual(firstDecision.kind, "approval")
        XCTAssertEqual(firstDecision.cardKind, "review")
        XCTAssertEqual(firstDecision.title, "Approve fixture decision")
        XCTAssertEqual(firstDecision.epicKey, "FIX-1")
        XCTAssertEqual(firstDecision.projectKey, "FIX")
        XCTAssertEqual(firstDecision.score, 0.75, accuracy: 0.0001)
        XCTAssertEqual(
            firstDecision.oldestFiledAt,
            ConductorJSON.parseDate("2026-01-02T03:04:05Z")
        )
        let secondDecision = summary.deskPreview[1]
        XCTAssertEqual(secondDecision.id, "decision-2")
        XCTAssertNil(secondDecision.epicKey)
        XCTAssertNil(secondDecision.projectKey)
        XCTAssertNil(secondDecision.oldestFiledAt)

        XCTAssertEqual(summary.projects.count, 2)
        XCTAssertEqual(summary.projects[0].id, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(summary.projects[0].key, "FIX")
        XCTAssertEqual(summary.projects[0].title, "Fixture Project")
        XCTAssertNil(summary.projects[1].key)

        XCTAssertTrue(summary.capabilities.terminalObserve)
        XCTAssertTrue(summary.capabilities.terminalReadyFrame)
        XCTAssertTrue(summary.capabilities.terminalAgentState)
        XCTAssertFalse(summary.capabilities.codingChats)

        let terminalList = try decode(
            [TerminalRecord].self,
            from: "[\(Fixtures.terminalRecordJSON), \(Fixtures.terminalRecordWithNullsJSON)]"
        )
        XCTAssertEqual(terminalList.count, 2)
        let full = terminalList[0]
        XCTAssertEqual(full.id, "a1b2c3d4")
        XCTAssertEqual(full.tmuxSession, "conductor-a1b2c3d4")
        XCTAssertEqual(full.label, "Fixture terminal")
        XCTAssertEqual(full.preset, .claude)
        XCTAssertEqual(full.cwd, "/srv/fixture/project")
        XCTAssertEqual(full.worktreePath, "/srv/fixture/worktrees/a1b2c3d4")
        XCTAssertEqual(full.repoID, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(full.createdAt, ConductorJSON.parseDate("2026-01-02T03:04:05.123Z"))
        XCTAssertFalse(full.external)
        XCTAssertEqual(full.status, .running)
        XCTAssertNil(full.exitStatus)
        XCTAssertEqual(full.attachedClients, 2)
        XCTAssertEqual(full.agentState, .working)
        XCTAssertEqual(full.paneCommand, "claude")
        XCTAssertEqual(full.lastActivityAt, ConductorJSON.parseDate("2026-01-02T03:05:06+00:00"))
        XCTAssertNil(full.attentionReason)

        let sparse = terminalList[1]
        XCTAssertEqual(sparse.id, "deadbeef")
        XCTAssertNil(sparse.label)
        XCTAssertEqual(sparse.preset, .shell)
        XCTAssertNil(sparse.worktreePath)
        XCTAssertNil(sparse.repoID)
        XCTAssertTrue(sparse.external)
        XCTAssertEqual(sparse.status, .exited)
        XCTAssertEqual(sparse.exitStatus, 0)
        XCTAssertEqual(sparse.attachedClients, 0)
        XCTAssertEqual(sparse.agentState, .unknown)
        XCTAssertNil(sparse.paneCommand)
        XCTAssertNil(sparse.lastActivityAt)
        XCTAssertNil(sparse.attentionReason)

        let sparseData = try ConductorJSON.encoder().encode(sparse)
        let sparseObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: sparseData) as? [String: Any]
        )
        for key in ["label", "worktree_path", "repo_id"] {
            XCTAssertTrue(sparseObject[key] is NSNull, "expected null for \(key)")
        }
        let roundTripped = try ConductorJSON.decoder().decode(TerminalRecord.self, from: sparseData)
        XCTAssertEqual(roundTripped, sparse)

        let fullData = try ConductorJSON.encoder().encode(full)
        let fullObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fullData) as? [String: Any]
        )
        XCTAssertTrue(fullObject["exit_status"] is NSNull, "expected null for exit_status")
        let roundTrippedFull = try ConductorJSON.decoder().decode(TerminalRecord.self, from: fullData)
        XCTAssertEqual(roundTrippedFull, full)

        let herdrRow = """
        {
          "name": "default",
          "created_at": "2026-01-02T03:04:05Z",
          "windows": 2,
          "attached_clients": 0,
          "agent_state": null,
          "pane_command": null,
          "last_activity_at": "2026-01-02T03:06:07Z",
          "attention_reason": null,
          "source": "herdr",
          "agent_count": 3,
          "workspaces": [
            {
              "workspace_id": "w-1",
              "number": 1,
              "label": "agentic-conductor",
              "focused": true,
              "tab_count": 5,
              "pane_count": 6,
              "agent_count": 2,
              "agent_status": "done",
              "agents": [
                {"pane_id": "p-1", "name": "lead", "agent": "agy", "agent_status": "done"},
                {"pane_id": "p-2", "name": "review", "agent": "codex", "agent_status": "idle"}
              ]
            },
            {
              "workspace_id": "w-2",
              "number": 2,
              "label": "hexline",
              "focused": false,
              "tab_count": 4,
              "pane_count": 4,
              "agent_count": 1,
              "agent_status": "working",
              "agents": [
                {"pane_id": "p-3", "name": "tests", "agent": "claude", "agent_status": "working"}
              ]
            }
          ]
        }
        """
        let unknownSourceRow = """
        {
          "name": "zellij-one",
          "created_at": "2026-01-02T03:04:05Z",
          "windows": 1,
          "attached_clients": 0,
          "agent_state": null,
          "pane_command": null,
          "last_activity_at": null,
          "attention_reason": null,
          "source": "zellij",
          "workspaces": [
            {"workspace_id": "bad", "number": 1, "label": "ok", "focused": false, "tab_count": 1, "pane_count": 1, "agent_status": "idle", "agents": []},
            {"number": 2, "label": "missing id", "tab_count": 1}
          ]
        }
        """
        let externalList = try decode(
            [ExternalTerminal].self,
            from: "[\(Fixtures.externalTerminalJSON), \(herdrRow), \(unknownSourceRow)]"
        )
        XCTAssertEqual(externalList.count, 3)
        let external = externalList[0]
        XCTAssertEqual(external.name, "fixture-external")
        XCTAssertEqual(external.createdAt, ConductorJSON.parseDate("2026-01-02T03:04:05Z"))
        XCTAssertEqual(external.windows, 3)
        XCTAssertEqual(external.attachedClients, 1)
        XCTAssertEqual(external.agentState, .needsYou)
        XCTAssertEqual(external.paneCommand, "bash")
        XCTAssertEqual(
            external.lastActivityAt,
            ConductorJSON.parseDate("2026-01-02T03:06:07.5Z")
        )
        XCTAssertEqual(external.attentionReason, .question)
        XCTAssertEqual(external.source, .tmux)
        XCTAssertTrue(external.workspaces.isEmpty)
        XCTAssertNil(external.agentCount)

        let herdr = externalList[1]
        XCTAssertEqual(herdr.source, .herdr)
        XCTAssertEqual(herdr.agentCount, 3)
        XCTAssertEqual(herdr.workspaces.count, 2)
        let firstWorkspace = herdr.workspaces[0]
        XCTAssertEqual(firstWorkspace.workspaceId, "w-1")
        XCTAssertEqual(firstWorkspace.label, "agentic-conductor")
        XCTAssertEqual(firstWorkspace.tabCount, 5)
        XCTAssertEqual(firstWorkspace.agentCount, 2)
        XCTAssertEqual(firstWorkspace.agentStatus, .done)
        XCTAssertTrue(firstWorkspace.focused)
        XCTAssertEqual(firstWorkspace.agents.map(\.paneId), ["p-1", "p-2"])
        XCTAssertEqual(firstWorkspace.agents.first?.agent, "agy")
        XCTAssertEqual(firstWorkspace.agents.first?.agentStatus, .done)
        XCTAssertEqual(herdr.workspaces[1].agentStatus, .working)

        let unknown = externalList[2]
        XCTAssertEqual(unknown.source, .unknown("zellij"))
        XCTAssertEqual(unknown.workspaces.count, 1)
        XCTAssertEqual(unknown.workspaces.first?.workspaceId, "bad")
    }

    func testDecodesTolerantTimestampsAndRejectsNonDates() throws {
        struct DateBox: Decodable {
            let date: Date
        }
        let reference = try XCTUnwrap(ConductorJSON.parseDate("2026-01-02T03:04:05Z"))
        let forms: [(fraction: String, offsetSeconds: Double)] = [
            ("", 0),
            (".1", 0.1),
            (".123456", 0.123456),
        ]
        for form in forms {
            let zulu = try decode(
                DateBox.self,
                from: "{\"date\": \"2026-01-02T03:04:05\(form.fraction)Z\"}"
            )
            let offset = try decode(
                DateBox.self,
                from: "{\"date\": \"2026-01-02T03:04:05\(form.fraction)+00:00\"}"
            )
            XCTAssertLessThan(
                abs(zulu.date.timeIntervalSince(offset.date)),
                0.001,
                "fraction \(form.fraction) differs between Z and +00:00"
            )
            XCTAssertLessThan(
                abs(zulu.date.timeIntervalSince(reference) - form.offsetSeconds),
                0.001,
                "timestamp with fraction \(form.fraction) has the wrong instant"
            )
        }
        XCTAssertThrowsError(try decode(DateBox.self, from: "{\"date\": \"not-a-date\"}"))
    }

    func testDecodesUnknownKeysPresetsReasonsAndAgentState() throws {
        let json = """
        {
          "id": "cafebabe",
          "tmux_session": "conductor-cafebabe",
          "label": null,
          "preset": "future_preset",
          "cwd": "/srv/fixture/future",
          "worktree_path": null,
          "repo_id": null,
          "created_at": "2026-01-02T03:04:05Z",
          "external": false,
          "status": "running",
          "exit_status": null,
          "attached_clients": 0,
          "agent_state": "future_state",
          "pane_command": null,
          "last_activity_at": null,
          "attention_reason": "future_reason",
          "unexpected_key": {"nested": true}
        }
        """
        let record = try decode(TerminalRecord.self, from: json)
        XCTAssertEqual(record.id, "cafebabe")
        XCTAssertEqual(record.preset, .unrecognized("future_preset"))
        XCTAssertEqual(record.preset.rawValue, "future_preset")
        XCTAssertEqual(record.attentionReason, .unrecognized("future_reason"))
        XCTAssertEqual(record.attentionReason?.rawValue, "future_reason")
        XCTAssertEqual(record.agentState, .unknown)
    }

    func testThrowsWhenTerminalRowMissesID() {
        let json = """
        {
          "tmux_session": "conductor-cafebabe",
          "label": null,
          "preset": "claude",
          "cwd": "/srv/fixture/future",
          "worktree_path": null,
          "repo_id": null,
          "created_at": "2026-01-02T03:04:05Z",
          "external": false,
          "status": "running",
          "exit_status": null,
          "attached_clients": 0
        }
        """
        XCTAssertThrowsError(try decode(TerminalRecord.self, from: json))
    }

    func testDecodesRunsDocumentWithNeedsInputAndFinishedRow() throws {
        let document = try decode(RunsDocument.self, from: Fixtures.runsDocumentJSON)

        XCTAssertEqual(document.window, "24h")
        XCTAssertEqual(document.generatedAt, ConductorJSON.parseDate("2026-01-02T03:10:00Z"))
        XCTAssertEqual(document.runs.count, 2)

        let running = document.runs[0]
        XCTAssertEqual(running.issueIdentifier, "HARN-1")
        XCTAssertEqual(running.id, "HARN-1")
        XCTAssertEqual(running.title, "Build the fixture")
        XCTAssertEqual(running.workflow, "build")
        XCTAssertEqual(running.agent, "claude")
        XCTAssertTrue(running.running)
        XCTAssertEqual(running.status, "running")
        XCTAssertEqual(running.phase, "implement")
        XCTAssertEqual(
            running.startedAt,
            ConductorJSON.parseDate("2026-01-02T03:04:05.123456Z")
        )
        XCTAssertNil(running.finishedAt)
        XCTAssertNil(running.durationSeconds)
        XCTAssertEqual(running.heartbeatSeconds ?? 0, 12.5, accuracy: 0.0001)
        XCTAssertEqual(running.tokens, 1234)
        XCTAssertEqual(running.host, "build-host-1")
        XCTAssertEqual(running.prURL, "https://github.com/org/repo/pull/7")
        XCTAssertFalse(running.escalated)
        XCTAssertEqual(running.activity, .working)
        XCTAssertEqual(running.needsInput, RunNeedsInput(count: 2, reason: "permission_prompt"))
        XCTAssertFalse(running.prWait)
        XCTAssertTrue(running.isNeedsYou)

        let finished = document.runs[1]
        XCTAssertEqual(finished.issueIdentifier, "HARN-2")
        XCTAssertEqual(finished.title, "Finished fixture")
        XCTAssertEqual(finished.workflow, "build")
        XCTAssertEqual(finished.agent, "codex")
        XCTAssertFalse(finished.running)
        XCTAssertEqual(finished.status, "done")
        XCTAssertEqual(finished.phase, "done")
        XCTAssertEqual(finished.startedAt, ConductorJSON.parseDate("2026-01-02T01:00:00Z"))
        XCTAssertEqual(finished.finishedAt, ConductorJSON.parseDate("2026-01-02T01:30:00Z"))
        XCTAssertEqual(finished.durationSeconds ?? 0, 1800, accuracy: 0.0001)
        XCTAssertNil(finished.heartbeatSeconds)
        XCTAssertEqual(finished.tokens, 99)
        XCTAssertEqual(finished.host, "build-host-2")
        XCTAssertNil(finished.prURL)
        XCTAssertTrue(finished.escalated)
        XCTAssertEqual(finished.activity, .unknown)
        XCTAssertNil(finished.needsInput)
        XCTAssertTrue(finished.prWait)
        XCTAssertTrue(finished.isNeedsYou)
    }

    func testDecodesRunRowsTolerantlyAndSkipsRowsWithoutIdentifier() throws {
        let json = """
        {
          "window": "24h",
          "runs": [
            {
              "issue_identifier": "HARN-10",
              "activity": "sleeping"
            },
            {
              "title": "Missing identifier"
            },
            {
              "issue_identifier": "HARN-11",
              "needs_input": {"count": 1, "reason": "future_reason"}
            }
          ]
        }
        """
        let document = try decode(RunsDocument.self, from: json)
        XCTAssertEqual(document.runs.map(\.issueIdentifier), ["HARN-10", "HARN-11"])

        let sparse = document.runs[0]
        XCTAssertNil(sparse.title)
        XCTAssertNil(sparse.workflow)
        XCTAssertNil(sparse.agent)
        XCTAssertFalse(sparse.running)
        XCTAssertNil(sparse.status)
        XCTAssertNil(sparse.phase)
        XCTAssertNil(sparse.startedAt)
        XCTAssertNil(sparse.finishedAt)
        XCTAssertNil(sparse.durationSeconds)
        XCTAssertNil(sparse.heartbeatSeconds)
        XCTAssertNil(sparse.tokens)
        XCTAssertNil(sparse.host)
        XCTAssertNil(sparse.prURL)
        XCTAssertFalse(sparse.escalated)
        XCTAssertEqual(sparse.activity, .unknown)
        XCTAssertNil(sparse.needsInput)
        XCTAssertFalse(sparse.prWait)
        XCTAssertFalse(sparse.isNeedsYou)

        let unknownReason = document.runs[1]
        XCTAssertEqual(unknownReason.needsInput?.count, 1)
        XCTAssertEqual(unknownReason.needsInput?.reason, "future_reason")
        XCTAssertTrue(unknownReason.isNeedsYou)
    }

    func testDecodesDaemonStateSummaryAndServiceHealthStatuses() throws {
        let summary = try decode(DaemonStateSummary.self, from: Fixtures.daemonStateJSON)

        XCTAssertTrue(summary.paused)
        XCTAssertEqual(summary.pausedReason, "maintenance window")
        XCTAssertEqual(summary.pausedAt, ConductorJSON.parseDate("2026-01-02T03:00:00Z"))
        XCTAssertEqual(
            summary.serviceHealth.map(\.id),
            ["daemon", "tracker", "webhook", "chat", "future"]
        )
        XCTAssertEqual(
            summary.serviceHealth.map(\.status),
            [.ok, .degraded, .offline, .unconfigured, .unknown]
        )

        let daemon = summary.serviceHealth[0]
        XCTAssertEqual(daemon.label, "Conductor daemon")
        XCTAssertTrue(daemon.required)
        XCTAssertTrue(daemon.configured)
        XCTAssertNil(daemon.reason)
        XCTAssertNil(daemon.impact)
        XCTAssertEqual(daemon.since, ConductorJSON.parseDate("2026-01-02T02:00:00Z"))

        let tracker = summary.serviceHealth[1]
        XCTAssertEqual(tracker.reason, "slow queries")
        XCTAssertEqual(tracker.impact, "slower lists")
        XCTAssertNil(tracker.since)

        let future = summary.serviceHealth[4]
        XCTAssertEqual(future.status, .unknown)
        XCTAssertEqual(future.status.rawValue, "unknown")
        XCTAssertNil(future.label)

        let empty = try decode(DaemonStateSummary.self, from: "{}")
        XCTAssertFalse(empty.paused)
        XCTAssertNil(empty.pausedReason)
        XCTAssertNil(empty.pausedAt)
        XCTAssertTrue(empty.serviceHealth.isEmpty)
    }

    func testDecodesTrackerItemsAndStatusIsClosed() throws {
        let list = try decode(TrackerItemList.self, from: Fixtures.trackerItemsJSON)

        XCTAssertEqual(list.total, 4)
        XCTAssertEqual(list.items.count, 4)
        XCTAssertEqual(
            list.items.map(\.status),
            [.running, .done, .waitingOnYou, .unknown("brand_new")]
        )

        let first = list.items[0]
        XCTAssertEqual(first.id, "item-1")
        XCTAssertEqual(first.level, "epic")
        XCTAssertEqual(first.key, "FIX-1")
        XCTAssertEqual(first.title, "Running epic")
        XCTAssertEqual(first.rank ?? 0, 1, accuracy: 0.0001)
        XCTAssertEqual(first.updatedAt, ConductorJSON.parseDate("2026-01-02T03:04:05Z"))

        let waiting = list.items[2]
        XCTAssertEqual(waiting.status, .waitingOnYou)
        XCTAssertEqual(waiting.status.rawValue, "waiting_on_you")
        XCTAssertNil(waiting.updatedAt)

        let projects = try decode([TrackerItem].self, from: Fixtures.trackerProjectsJSON)
        XCTAssertEqual(projects.count, 2)
        XCTAssertEqual(projects[0].key, "FIX")
        XCTAssertEqual(projects[0].title, "Fixture Project")
        XCTAssertNil(projects[1].key)
        XCTAssertEqual(projects[1].status, .unknown("brand_new"))
        XCTAssertEqual(projects[1].status.rawValue, "brand_new")

        for status in [TrackerItemStatus.done, .cancelled, .failed, .split, .closed] {
            XCTAssertTrue(status.isClosed, "\(status) should be closed")
        }
        for status in [
            TrackerItemStatus.running,
            .waitingOnYou,
            .yourHands,
            .blocked,
            .inProgress,
            .unknown("brand_new"),
            .unknown("unknown"),
        ] {
            XCTAssertFalse(status.isClosed, "\(status) should be open")
        }

        let planned = TrackerItemStatus(rawValue: "planned")
        XCTAssertEqual(planned, .unknown("planned"))
        XCTAssertEqual(planned.rawValue, "planned")
        XCTAssertFalse(planned.isClosed)
        let encodedPlanned = try ConductorJSON.encoder().encode(planned)
        XCTAssertEqual(try ConductorJSON.decoder().decode(TrackerItemStatus.self, from: encodedPlanned), .unknown("planned"))

        let missingStatus = try decode(
            TrackerItem.self,
            from: #"{"id":"item-5","title":"No status"}"#
        )
        XCTAssertEqual(missingStatus.status, .unknown("unknown"))
        XCTAssertEqual(missingStatus.status.rawValue, "unknown")
    }

    func testEncodesTerminalCreateRequestWithOnlySetSnakeCaseKeys() throws {
        let presetOnly = TerminalCreateRequest(preset: .claude)
        let presetData = try ConductorJSON.encoder().encode(presetOnly)
        let presetObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: presetData) as? [String: Any]
        )
        XCTAssertEqual(Set(presetObject.keys), ["preset"])
        XCTAssertEqual(presetObject["preset"] as? String, "claude")

        let full = TerminalCreateRequest(
            preset: .agy,
            repoID: "11111111-2222-3333-4444-555555555555",
            cwd: "/srv/fixture/project",
            worktree: true,
            bypassPermissions: true,
            label: "Fixture label"
        )
        let fullData = try ConductorJSON.encoder().encode(full)
        let fullObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fullData) as? [String: Any]
        )
        XCTAssertEqual(
            Set(fullObject.keys),
            ["preset", "repo_id", "cwd", "worktree", "bypass_permissions", "label"]
        )
        XCTAssertEqual(fullObject["preset"] as? String, "agy")
        XCTAssertEqual(fullObject["repo_id"] as? String, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(fullObject["cwd"] as? String, "/srv/fixture/project")
        XCTAssertEqual(fullObject["worktree"] as? Bool, true)
        XCTAssertEqual(fullObject["bypass_permissions"] as? Bool, true)
        XCTAssertEqual(fullObject["label"] as? String, "Fixture label")
    }

    func testDecodesDeskDecisionListFixture() throws {
        let list = try decode(DeskDecisionList.self, from: Fixtures.deskDecisionsJSON)
        XCTAssertTrue(list.filterLive)
        XCTAssertEqual(list.awaitingBrief, 0)
        XCTAssertEqual(list.decisions.count, 1)
        let decision = list.decisions[0]
        XCTAssertEqual(decision.id, "o1")
        XCTAssertEqual(decision.title, "Restart hostd after the deploy")
        XCTAssertEqual(decision.kind, "approval")
        XCTAssertEqual(decision.cardKind, "work_order")
        XCTAssertEqual(decision.projectKey, "HARN")
        XCTAssertEqual(decision.options.map(\.id), ["done", "close"])
        XCTAssertEqual(decision.options[0].label, "Done — resume & verify")
        XCTAssertEqual(decision.options[0].consequences, ["The run resumes and verifies"])
        XCTAssertEqual(decision.brief?.context.lead, "CoS")
        XCTAssertNil(decision.epic)
        let withEpic = try decode(DeskDecision.self, from: """
        {"id": "d1", "kind": "approval", "card_kind": "decision",
         "epic": {"id": "e1", "key": "HARN-1", "title": "Epic"}}
        """)
        XCTAssertEqual(withEpic.epic?.id, "e1")
        XCTAssertEqual(withEpic.epic?.key, "HARN-1")
        XCTAssertEqual(withEpic.epic?.title, "Epic")
        let nullEpic = try decode(DeskDecision.self, from: """
        {"id": "d2", "kind": "approval", "card_kind": "decision", "epic": null}
        """)
        XCTAssertNil(nullEpic.epic)
        let titlelessEpic = try decode(DeskDecision.self, from: """
        {"id": "d3", "kind": "approval", "card_kind": "decision", "epic": {"id": "e1"}}
        """)
        XCTAssertNil(titlelessEpic.epic)
        XCTAssertEqual(decision.brief?.context.bullets, ["1 ticket waits on this step"])
        XCTAssertEqual(decision.brief?.ask.question, "Restart hostd after the deploy")
        XCTAssertEqual(decision.brief?.steps.count, 3)
        XCTAssertEqual(decision.brief?.steps[0].text, "Pull the release tag")
        XCTAssertEqual(
            decision.brief?.steps[0].cmd,
            "cd /opt/conductor && git fetch origin && git checkout --detach v0.9.0"
        )
        XCTAssertNil(decision.brief?.steps[2].cmd)
        XCTAssertEqual(decision.members.count, 1)
        XCTAssertEqual(decision.members[0].itemKey, "HARN-201")
        XCTAssertEqual(decision.members[0].gateKind, "approval")
        XCTAssertEqual(decision.oldestFiledAt, ConductorJSON.parseDate("2026-10-28T09:00:00Z"))
        XCTAssertEqual(decision.chat?.sessionId, "S1")
        XCTAssertEqual(decision.chat?.messages, 2)
        XCTAssertEqual(decision.chat?.turnInProgress, true)
    }

    func testDecodesDeskRecommendationStringAndObject() throws {
        let bare = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d1\",\"recommendation\":\"O1\"}"
        )
        XCTAssertEqual(bare.recommendation?.optionId, "O1")
        XCTAssertNil(bare.recommendation?.why)

        let object = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d2\",\"recommendation\":{\"option_id\":\"O1\",\"why\":\"x\"}}"
        )
        XCTAssertEqual(object.recommendation?.optionId, "O1")
        XCTAssertEqual(object.recommendation?.why, "x")
    }

    func testDecodesLenientDecisionFieldsAndTitleFallbacks() throws {
        let minimal = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d-min\",\"unexpected_key\":{\"nested\":true}}"
        )
        XCTAssertEqual(minimal.id, "d-min")
        XCTAssertTrue(minimal.options.isEmpty)
        XCTAssertNil(minimal.brief)
        XCTAssertEqual(minimal.title, "Decision")

        let memberQuestion = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d-member\",\"members\":[{\"question\":\"Approve deploy?\"}]}"
        )
        XCTAssertEqual(memberQuestion.title, "Approve deploy?")

        let contextOnly = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d-context\",\"context\":\"A context line\"}"
        )
        XCTAssertEqual(contextOnly.title, "A context line")

        let itemTitle = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d-item\",\"members\":[{\"item\":{\"key\":\"HARN-1\",\"title\":\"Item title\"}}]}"
        )
        XCTAssertEqual(itemTitle.title, "Item title")
    }

    func testDecodesDecisionWithBriefMissingAskAsNilBrief() throws {
        let decision = try decode(
            DeskDecision.self,
            from: "{\"id\":\"d-brief\",\"brief\":{\"context\":{\"lead\":\"CoS\",\"bullets\":[]}}}"
        )
        XCTAssertNil(decision.brief)
        XCTAssertEqual(decision.id, "d-brief")
    }

    func testDecisionListThrowsWhenDecisionsShapeIsWrong() {
        XCTAssertThrowsError(
            try decode(DeskDecisionList.self, from: "{\"decisions\":5}")
        )
    }

    func testDecodesConductorSessionFixture() throws {
        let view = try decode(ConductorSessionView.self, from: Fixtures.conductorSessionJSON)
        XCTAssertEqual(view.session.id, "S1")
        XCTAssertEqual(view.session.status, "open")
        XCTAssertEqual(view.session.turns, 2)
        XCTAssertTrue(view.turnInProgress)
        XCTAssertEqual(view.messages.count, 2)
        XCTAssertEqual(view.messages[0].role, "user")
        XCTAssertEqual(view.messages[0].text, "How long would the restart take on the host?")
        XCTAssertEqual(view.messages[1].role, "assistant")
        XCTAssertEqual(
            view.messages[1].text,
            "About two minutes on build-host-2. The daemon and hostd both restart, and the handshake check runs once they answer."
        )
    }

    func testStripsUserScopeLineAndPrefersOperatorText() throws {
        let json = """
        {
          "id": "S-scope",
          "status": "open",
          "messages": [
            {
              "role": "user",
              "text": "Scope: HARN. Answer and order for this project only.\\n\\nShow me the order"
            },
            {
              "role": "user",
              "text": "raw text",
              "operatorText": "operator words"
            },
            {
              "role": "user",
              "text": "raw text",
              "operatorText": "Scope: HARN. Answer and order for this project only.\\n\\nclean words"
            }
          ]
        }
        """
        let view = try decode(ConductorSessionView.self, from: json)
        XCTAssertEqual(view.messages.map(\.text), [
            "Show me the order",
            "operator words",
            "clean words",
        ])
    }

    func testAssistantPartsJoinTextCountToolsAndDropInvalidMessages() throws {
        let json = """
        {
          "id": "S-parts",
          "status": "open",
          "messages": [
            {
              "role": "assistant",
              "parts": [
                {"type": "text", "text": "First line"},
                {"type": "tool_use", "name": "read"},
                {"type": "text", "text": "Second line"},
                {"type": "tool_result", "output": "ok"}
              ]
            },
            {"role": "system", "text": "hidden"},
            {"role": "assistant", "parts": []},
            {"role": "user", "text": "   "}
          ]
        }
        """
        let view = try decode(ConductorSessionView.self, from: json)
        XCTAssertEqual(view.messages.count, 1)
        XCTAssertEqual(view.messages[0].text, "First line\n\nSecond line")
        XCTAssertEqual(view.messages[0].toolCount, 2)
    }

    func testDecodesConductorChatsKeepingUnknownKindRaw() throws {
        let json = """
        {
          "chats": [
            {"session_id": "c1", "kind": "main", "label": "main", "url": "u1", "open": true},
            {"session_id": "c2", "kind": "project", "label": "p", "url": "u2", "open": true},
            {"session_id": "c3", "kind": "decision", "label": "d", "url": "u3", "open": false},
            {"session_id": "c4", "kind": "future_kind", "label": "f", "url": "u4", "open": true}
          ]
        }
        """
        let list = try decode(ConductorChatList.self, from: json)
        XCTAssertEqual(list.chats.count, 4)
        XCTAssertEqual(list.chats.map(\.kind), ["main", "project", "decision", "future_kind"])
        XCTAssertEqual(list.chats.map(\.sessionId), ["c1", "c2", "c3", "c4"])
    }

    func testDecodesCodingChatViewFromMergedServerFixture() throws {
        let view = try decode(CodingChatView.self, from: Fixtures.codingChatViewJSON)

        XCTAssertEqual(view.id, "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(view.label, "proj")
        XCTAssertEqual(view.harness, .claude)
        XCTAssertEqual(view.model, "m-claude")
        XCTAssertEqual(view.effort, "medium")
        XCTAssertEqual(view.mode, .build)
        XCTAssertNil(view.repoId)
        XCTAssertEqual(view.cwd, "/work/proj")
        XCTAssertEqual(view.worktreePath, "/home/u/.worktrees/proj-chat")
        XCTAssertEqual(view.branch, "coding/chat")
        XCTAssertTrue(view.isolated)
        XCTAssertTrue(view.buildAllowed)
        XCTAssertEqual(view.sessionId, "sess-1")
        XCTAssertEqual(view.status, .idle)
        XCTAssertEqual(view.lastPreview, "Done.")
        XCTAssertEqual(view.turns, 2)
        XCTAssertEqual(view.createdAt, ConductorJSON.parseDate("2026-12-26T03:00:00+00:00"))
        XCTAssertEqual(view.lastTurnAt, ConductorJSON.parseDate("2026-12-26T03:05:00+00:00"))
        XCTAssertEqual(view.error, "The agent failed.")

        XCTAssertEqual(view.activeTurn?.turnId, "turn-1")
        XCTAssertEqual(view.activeTurn?.state, "running")
        XCTAssertEqual(view.activeTurn?.startedAt, ConductorJSON.parseDate("2026-12-26T03:04:00+00:00"))
        XCTAssertEqual(
            view.activeTurn?.streamPath,
            "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
        )

        XCTAssertEqual(view.messages.count, 3)
        XCTAssertEqual(view.messages.map(\.imported), [true, true, false])
        let user = view.messages[0]
        XCTAssertTrue(user.isUser)
        XCTAssertEqual(user.text, "hello from operator")
        XCTAssertEqual(user.createdAt, ConductorJSON.parseDate("2026-12-26T03:01:00+00:00"))

        let assistant = view.messages[1]
        XCTAssertTrue(assistant.isAssistant)
        XCTAssertEqual(assistant.parts.count, 3)
        XCTAssertEqual(assistant.parts[0], .text("working"))
        guard case .tool(let tool) = assistant.parts[1] else {
            return XCTFail("expected a tool part")
        }
        XCTAssertEqual(tool.id, "tool-1")
        XCTAssertEqual(tool.name, "Read")
        XCTAssertEqual(tool.path, "src/app.swift")
        XCTAssertFalse(tool.isError)
        XCTAssertTrue(tool.isFinished)
        XCTAssertEqual(tool.inputSummary, "Read app.swift")
        XCTAssertEqual(tool.resultChars, 12)
        XCTAssertEqual(assistant.parts[2], .compact(trigger: "auto"))

        XCTAssertEqual(
            view.options?.harnesses.map(\.harness),
            [CodingHarness.claude, CodingHarness.agy, CodingHarness.codex]
        )
        XCTAssertEqual(
            view.options?.option(for: .claude)?.models.first?.efforts,
            ["low", "medium", "high"]
        )
        XCTAssertFalse(view.options?.option(for: .codex)?.chatReady ?? true)

        let usage = try XCTUnwrap(view.summary.usage)
        XCTAssertEqual(usage.inputTokens, 2200)
        XCTAssertEqual(usage.outputTokens, 500)
        XCTAssertEqual(usage.cacheReadTokens, 9000)
        XCTAssertEqual(usage.cacheWriteTokens, 340)
        XCTAssertEqual(usage.costUSD, 0.34)
        XCTAssertEqual(usage.contextTokens, 84000)
        XCTAssertEqual(usage.contextWindow, 200_000)
        XCTAssertEqual(usage.contextPercent, 42)
        XCTAssertEqual(usage.contextFraction ?? 0, 0.42, accuracy: 0.0001)
        XCTAssertEqual(usage.cacheHitPercent, 78)

        XCTAssertEqual(view.queuedMessages.count, 1)
        let queued = view.queuedMessages[0]
        XCTAssertEqual(queued.id, "q1")
        XCTAssertEqual(queued.text, "Also capture the Settings theme picker in both Light and Dark.")
        XCTAssertEqual(queued.createdAt, ConductorJSON.parseDate("2026-12-26T03:04:30+00:00"))
    }

    func testDecodesCodingTurnSendResultStartedAndQueued() throws {
        let queuedJSON = """
        {
          "chat_id": "chat-2",
          "state": "queued",
          "turn_id": "turn-1",
          "stream": "/api/v1/coding-chats/chat-2/turns/turn-1/stream",
          "queued_message": {"id": "q1", "text": "first", "created_at": "2026-12-26T03:04:30+00:00"},
          "queued_messages": [
            {"id": "q1", "text": "first", "created_at": "2026-12-26T03:04:30+00:00"},
            {"id": "q2", "text": "second"}
          ]
        }
        """
        let queued = try decode(CodingTurnSendResult.self, from: queuedJSON)
        guard case .queued(let single, let queue) = queued else {
            return XCTFail("expected queued result, got \(queued)")
        }
        XCTAssertEqual(single?.id, "q1")
        XCTAssertEqual(queue.map(\.id), ["q1", "q2"])
        XCTAssertEqual(queue.map(\.text), ["first", "second"])

        let started = try decode(CodingTurnSendResult.self, from: Fixtures.codingTurnStartedJSON)
        guard case .started(let turn) = started else {
            return XCTFail("expected started result, got \(started)")
        }
        XCTAssertEqual(turn.turnId, "turn-1")
        XCTAssertEqual(
            turn.streamPath,
            "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
        )
    }

    func testCodingUsageTextFormatsTokensContextAndDetail() throws {
        let tokenCases: [(Int, String)] = [
            (0, "0"),
            (950, "950"),
            (8_400, "8.4k"),
            (84_000, "84k"),
            (200_000, "200k"),
            (1_000_000, "1M"),
            (1_200_000, "1.2M"),
        ]
        for (count, expected) in tokenCases {
            XCTAssertEqual(CodingUsageText.tokens(count), expected, "tokens(\(count))")
        }

        let withContext = try decode(
            CodingChatUsage.self,
            from: """
            {"input_tokens": 2200, "cache_read_tokens": 9000, "cache_write_tokens": 340,
             "cost_usd": 0.34, "context_tokens": 84000, "context_window": 200000}
            """
        )
        XCTAssertEqual(CodingUsageText.contextLine(withContext), "42% · 84k / 200k")
        XCTAssertEqual(
            CodingUsageText.detailLine(withContext, turns: 12),
            "Cache hit 78% · 12 turns · $0.34"
        )

        let withoutWindow = try decode(
            CodingChatUsage.self,
            from: "{\"context_tokens\": 84000}"
        )
        XCTAssertNil(CodingUsageText.contextLine(withoutWindow))
        XCTAssertEqual(
            CodingUsageText.detailLine(withoutWindow, turns: 2),
            "2 turns"
        )
        XCTAssertEqual(CodingUsageText.detailLine(nil, turns: 1), "1 turn")

        let withoutCost = try decode(
            CodingChatUsage.self,
            from: "{\"input_tokens\": 2200, \"cache_read_tokens\": 9000, \"cache_write_tokens\": 340}"
        )
        XCTAssertEqual(
            CodingUsageText.detailLine(withoutCost, turns: 2),
            "Cache hit 78% · 2 turns"
        )
    }

    func testDropsMalformedCodingRowsAndUnknownPartsAndDecodesUnknownEnums() throws {
        let json = """
        {
          "id": "chat-1",
          "label": "x",
          "harness": "pi",
          "model": "m",
          "effort": "high",
          "mode": "yolo",
          "cwd": "/work/x",
          "status": "paused",
          "messages": [
            {"text": "missing role"},
            {"role": 7, "text": "bad role"},
            {
              "role": "assistant",
              "parts": [
                {"type": "text", "text": "kept"},
                {"type": "mystery", "data": 1},
                {"type": "tool", "id": "t1", "name": "Grep"}
              ]
            },
            {"role": "user", "text": "hi"}
          ]
        }
        """
        let view = try decode(CodingChatView.self, from: json)
        XCTAssertEqual(view.harness, .unknown("pi"))
        XCTAssertEqual(view.status, .unknown("paused"))
        XCTAssertEqual(view.mode, .build)
        XCTAssertEqual(view.messages.count, 2)
        XCTAssertEqual(view.messages[0].role, "assistant")
        XCTAssertEqual(view.messages[0].parts.count, 2)
        XCTAssertEqual(view.messages[0].parts[0], .text("kept"))
        guard case .tool(let tool) = view.messages[0].parts[1] else {
            return XCTFail("expected a tool part")
        }
        XCTAssertEqual(tool.id, "t1")
        XCTAssertEqual(tool.name, "Grep")
        XCTAssertTrue(tool.isFinished)
        XCTAssertEqual(view.messages[1].text, "hi")

        // Missing usage, null usage and malformed usage decode to nil without failing the chat.
        XCTAssertNil(view.summary.usage)
        let nullUsage = try decode(
            CodingChatView.self,
            from: "{\"id\": \"chat-null\", \"status\": \"idle\", \"messages\": [], \"usage\": null}"
        )
        XCTAssertNil(nullUsage.summary.usage)
        let stringUsage = try decode(
            CodingChatView.self,
            from: "{\"id\": \"chat-string\", \"status\": \"idle\", \"messages\": [], \"usage\": \"nope\"}"
        )
        XCTAssertNil(stringUsage.summary.usage)

        // Missing token counts read as 0; a zero or null window leaves the context numbers nil.
        let zeroWindow = try decode(
            CodingChatView.self,
            from: """
            {"id": "chat-zero", "status": "idle", "messages": [],
             "usage": {"input_tokens": 100, "context_tokens": 50, "context_window": 0}}
            """
        )
        let zeroUsage = try XCTUnwrap(zeroWindow.summary.usage)
        XCTAssertEqual(zeroUsage.inputTokens, 100)
        XCTAssertEqual(zeroUsage.outputTokens, 0)
        XCTAssertEqual(zeroUsage.cacheReadTokens, 0)
        XCTAssertEqual(zeroUsage.cacheWriteTokens, 0)
        XCTAssertNil(zeroUsage.contextFraction)
        XCTAssertNil(zeroUsage.contextPercent)
        XCTAssertNil(zeroUsage.costUSD)

        let nullWindow = try decode(
            CodingChatView.self,
            from: """
            {"id": "chat-null-window", "status": "idle", "messages": [],
             "usage": {"context_tokens": 50, "context_window": null}}
            """
        )
        let nullUsageValue = try XCTUnwrap(nullWindow.summary.usage)
        XCTAssertEqual(nullUsageValue.contextTokens, 50)
        XCTAssertNil(nullUsageValue.contextWindow)
        XCTAssertNil(nullUsageValue.contextFraction)
        XCTAssertNil(nullUsageValue.contextPercent)

        // Cache hit is nil with a zero denominator; an over-full context clamps to 1.0.
        let emptyUsage = try decode(
            CodingChatView.self,
            from: """
            {"id": "chat-empty", "status": "idle", "messages": [],
             "usage": {"input_tokens": 0, "cache_read_tokens": 0, "cache_write_tokens": 0,
                       "context_tokens": 250, "context_window": 200}}
            """
        )
        let emptyValue = try XCTUnwrap(emptyUsage.summary.usage)
        XCTAssertNil(emptyValue.cacheHitPercent)
        XCTAssertEqual(emptyValue.contextFraction ?? 0, 1.0, accuracy: 0.0001)
        XCTAssertEqual(emptyValue.contextPercent, 100)

        // Queued entries without an id or text are dropped; a missing list reads [].
        XCTAssertTrue(view.queuedMessages.isEmpty)
        let queuedView = try decode(
            CodingChatView.self,
            from: """
            {"id": "chat-queued", "status": "idle", "messages": [],
             "queued_messages": [
               {"text": "missing id"},
               {"id": "q-missing-text"},
               {"id": "q1", "text": "kept", "created_at": "2026-12-26T03:04:30+00:00"},
               "not an object"
             ]}
            """
        )
        XCTAssertEqual(queuedView.queuedMessages.map(\.id), ["q1"])
        XCTAssertEqual(queuedView.queuedMessages.first?.text, "kept")
        XCTAssertEqual(
            queuedView.queuedMessages.first?.createdAt,
            ConductorJSON.parseDate("2026-12-26T03:04:30+00:00")
        )
    }

    func testDerivesCodingToolInputSummaryFromCardAndInput() throws {
        let json = """
        {
          "id": "chat-1",
          "status": "idle",
          "messages": [
            {
              "role": "assistant",
              "parts": [
                {
                  "type": "tool",
                  "id": "a",
                  "name": "capture",
                  "card": {"title": "Capture idea", "brief": "long"},
                  "input": {"command": "ignored"}
                },
                {"type": "tool", "id": "b", "name": "Bash", "input": {"command": "swift test"}},
                {"type": "tool", "id": "c", "name": "Read", "input": {"file_path": "src/app.swift"}},
                {"type": "tool", "id": "d", "name": "Noop", "input": {"other": "x"}},
                {
                  "type": "tool",
                  "id": "e",
                  "name": "Read",
                  "inputText": "{\\\"Path\\\":\\\"a.swift\\\"}",
                  "resultText": "line one…",
                  "resultChars": 4812
                },
                {"type": "tool", "id": "f", "name": "Read", "inputText": 42}
              ]
            }
          ]
        }
        """
        let view = try decode(CodingChatView.self, from: json)
        let parts = view.messages[0].parts
        XCTAssertEqual(parts.count, 6)
        var tools: [CodingToolCall] = []
        for part in parts {
            if case .tool(let tool) = part {
                tools.append(tool)
            }
        }
        XCTAssertEqual(tools.count, 6)
        XCTAssertEqual(
            tools.map(\.inputSummary),
            ["Capture idea", "swift test", "src/app.swift", "", "", ""]
        )
        XCTAssertTrue(tools.allSatisfy(\.isFinished))
        XCTAssertEqual(tools[4].inputText, "{\"Path\":\"a.swift\"}")
        XCTAssertEqual(tools[4].resultText, "line one…")
        XCTAssertEqual(tools[4].resultChars, 4812)
        XCTAssertNil(tools[5].inputText)
        XCTAssertNil(tools[5].resultText)
        XCTAssertNil(tools[5].resultChars)
    }

    func testDecodesCodingChatsCapabilityWithFalseDefault() throws {
        let withoutKey = try decode(MobileSummary.self, from: Fixtures.mobileSummaryJSON)
        XCTAssertFalse(withoutKey.capabilities.codingChats)

        let withKeyJSON = Fixtures.mobileSummaryJSON.replacingOccurrences(
            of: "\"terminal_agent_state\": true",
            with: "\"terminal_agent_state\": true,\n        \"coding_chats\": true"
        )
        let withKey = try decode(MobileSummary.self, from: withKeyJSON)
        XCTAssertTrue(withKey.capabilities.codingChats)
    }

    func testDecodesExternalCodingSessionsAndDropsMalformedUpdatedAt() throws {
        struct ExternalSessionsBody: Decodable {
            let sessions: LossyArray<ExternalCodingSession>
        }
        let json = """
        {
          "sessions": [
            {
              "session_id": "11111111-1111-1111-1111-111111111111",
              "harness": "codex",
              "title": "Refresh shared HUD chrome",
              "cwd": "/srv/x",
              "updated_at": "2026-12-26T03:00:00Z",
              "in_herdr": true,
              "coding_chat_id": null
            },
            {
              "session_id": "22222222-2222-2222-2222-222222222222",
              "harness": "claude",
              "title": "hl-stacks-rc",
              "cwd": null,
              "updated_at": "2026-12-26T02:00:00Z",
              "in_herdr": false,
              "coding_chat_id": "chat-9"
            },
            {
              "session_id": "33333333-3333-3333-3333-333333333333",
              "harness": "agy",
              "title": "Malformed timestamp",
              "cwd": "/srv/y",
              "updated_at": "not-a-date",
              "in_herdr": false,
              "coding_chat_id": null
            }
          ]
        }
        """
        let body = try decode(ExternalSessionsBody.self, from: json)
        XCTAssertEqual(body.sessions.values.count, 2)
        let first = body.sessions.values[0]
        XCTAssertEqual(first.sessionId, "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(first.harness, .codex)
        XCTAssertEqual(first.title, "Refresh shared HUD chrome")
        XCTAssertEqual(first.cwd, "/srv/x")
        XCTAssertEqual(first.updatedAt, ConductorJSON.parseDate("2026-12-26T03:00:00Z"))
        XCTAssertTrue(first.inHerdr)
        XCTAssertNil(first.codingChatId)

        let second = body.sessions.values[1]
        XCTAssertEqual(second.harness, .claude)
        XCTAssertNil(second.cwd)
        XCTAssertFalse(second.inHerdr)
        XCTAssertEqual(second.codingChatId, "chat-9")
    }

    func testDecodesEpicChatSnapshotActionsDecisionAndPolicy() throws {
        let snapshotJSON = """
        {
          "epic_id": "e1",
          "agent_ready": true,
          "turn_in_progress": true,
          "session": {
            "id": "s1",
            "number": 1,
            "harness": "claude",
            "model": "m-claude",
            "effort": "high",
            "status": "open",
            "turns": 2,
            "usage": {
              "input_tokens": 100,
              "output_tokens": 20,
              "cache_read_tokens": 300,
              "cache_write_tokens": 10,
              "cost_usd": 0.12,
              "context_tokens": 420,
              "context_window": 1000
            },
            "opened_at": "2026-12-29T10:00:00Z",
            "last_turn_at": "2026-12-29T10:05:00Z",
            "closed_at": null,
            "messages": [
              {
                "role": "user",
                "text": "hello",
                "createdAt": "2026-12-29T10:01:00Z"
              },
              {
                "role": "assistant",
                "parts": [
                  {"type": "text", "text": "Working"},
                  {"type": "tool", "id": "t1", "name": "Read", "path": "a.swift", "isError": false}
                ],
                "createdAt": "2026-12-29T10:02:00Z"
              }
            ],
            "queued_messages": [
              {"id": "q1", "text": "next", "created_at": "2026-12-29T10:03:00Z"}
            ]
          }
        }
        """
        let snapshot = try decode(EpicChatSnapshot.self, from: snapshotJSON)
        XCTAssertTrue(snapshot.agentReady)
        XCTAssertTrue(snapshot.turnInProgress)
        XCTAssertEqual(snapshot.session?.id, "s1")
        XCTAssertEqual(snapshot.session?.usage?.inputTokens, 100)
        XCTAssertEqual(snapshot.session?.usage?.contextTokens, 420)
        XCTAssertEqual(snapshot.messages.count, 2)
        XCTAssertEqual(snapshot.messages[0].text, "hello")
        XCTAssertEqual(
            snapshot.messages[0].createdAt,
            ConductorJSON.parseDate("2026-12-29T10:01:00Z")
        )
        XCTAssertEqual(
            snapshot.messages[1].createdAt,
            ConductorJSON.parseDate("2026-12-29T10:02:00Z")
        )
        XCTAssertEqual(snapshot.messages[1].parts.count, 2)
        XCTAssertEqual(snapshot.queuedMessages.map(\.id), ["q1"])

        let emptySnapshot = try decode(
            EpicChatSnapshot.self,
            from: "{\"epic_id\": \"e1\", \"agent_ready\": false, \"session\": null, \"turn_in_progress\": false}"
        )
        XCTAssertFalse(emptySnapshot.agentReady)
        XCTAssertNil(emptySnapshot.session)
        XCTAssertTrue(emptySnapshot.messages.isEmpty)
        XCTAssertTrue(emptySnapshot.queuedMessages.isEmpty)

        let actionsJSON = """
        {
          "session": {"id": "s1", "turns": 4},
          "turn_in_progress": false,
          "truncated": true,
          "actions": [
            {"id": "a1", "kind": "answer", "at": "2026-12-29T10:00:00Z", "item_key": "HARN-1", "decision": {"id": "d1", "question": "Q", "decision": "D", "rationale": null, "status": "active", "created_at": "2026-12-29T09:00:00Z"}},
            {"id": "a2", "kind": "wave", "at": "2026-12-29T10:01:00Z", "filed": ["A-1", "A-2"]},
            {"id": "a3", "kind": "decision", "at": "2026-12-29T10:02:00Z", "decision": {"id": "d2", "question": "[operator] next wave", "decision": "D2", "rationale": "R", "status": "active"}},
            {"id": "a4", "kind": "handoff", "at": "2026-12-29T10:03:00Z", "item_key": "HARN-2", "red_line": "money", "settled": true},
            {"id": "a5", "kind": "future_kind", "at": "2026-12-29T10:04:00Z"},
            {"kind": "answer", "at": "2026-12-29T10:05:00Z"}
          ]
        }
        """
        let list = try decode(EpicActionList.self, from: actionsJSON)
        XCTAssertEqual(list.actions.map(\.id), ["a1", "a2", "a3", "a4"])
        XCTAssertEqual(
            list.actions.map(\.kind),
            [.answer, .wave, .decision, .handoff]
        )
        XCTAssertTrue(list.truncated)
        XCTAssertEqual(list.session?.id, "s1")
        XCTAssertEqual(list.session?.turns, 4)
        XCTAssertNil(list.actions[0].deskDecisionId)

        let deskLinked = try decode(
            EpicActionList.self,
            from: "{\"actions\": [{\"id\": \"h1\", \"kind\": \"handoff\", \"desk_decision_id\": \" dec-1 \"}, {\"id\": \"h2\", \"kind\": \"handoff\", \"desk_decision_id\": \"\"}]}"
        )
        XCTAssertEqual(deskLinked.actions[0].deskDecisionId, "dec-1")
        XCTAssertNil(deskLinked.actions[1].deskDecisionId)

        let decision = try decode(
            EpicDecision.self,
            from: "{\"id\": \"d1\", \"question\": \"Q\", \"decision\": \"D\", \"rationale\": null}"
        )
        XCTAssertEqual(decision.rationale, "")

        let policy = try decode(
            EpicPolicy.self,
            from: "{\"epic_mode\": \"standard\", \"auto_drive_policy\": {}}"
        )
        XCTAssertEqual(policy.epicMode, .standard)
        XCTAssertEqual(policy.uiDesignBoard, "required")
        XCTAssertEqual(policy.releaseCloseout, "manual")
        XCTAssertNil(policy.northStarBrief)
        XCTAssertTrue(policy.guardrails.isEmpty)
        XCTAssertFalse(policy.hasNorthStarBrief)
    }

    func testDecodesRoadmapEpicAutopilotBlockAndTrackerExtras() throws {
        let roadmapEpicJSON = """
        {
          "id": "e1",
          "key": "HARN-1",
          "title": "Epic one",
          "status": "running",
          "epic_mode": "autopilot",
          "has_north_star_brief": true,
          "decision_count": 5,
          "features": [
            {"id": "f1", "status": "running"},
            {"id": "f2", "status": "in_progress"},
            {"id": "f3", "status": "waiting_external"},
            {"id": "f4", "status": "blocked"},
            {"id": "f5", "status": "running", "outcome": "done"},
            {"id": "f6", "status": "running", "outcome": "failed"},
            {"id": "f7", "status": "running", "outcome": "cancelled"}
          ]
        }
        """
        let epic = try decode(RoadmapEpic.self, from: roadmapEpicJSON)
        XCTAssertEqual(epic.epicMode, .autopilot)
        XCTAssertTrue(epic.hasNorthStarBrief)
        XCTAssertEqual(epic.decisionCount, 5)
        XCTAssertEqual(epic.running, 3)
        XCTAssertEqual(epic.done, 1)
        XCTAssertEqual(epic.counted, 6)
        XCTAssertEqual(epic.overview.running, 3)

        let featureJSON = """
        {
          "id": "f1", "key": "HARN-7", "title": "Feature", "status": "running",
          "blockers": [
            {"id": "b1", "key": "HARN-9", "title": "Dep", "status": "running",
             "open_gate": true, "waiting_task_key": "HARN-12"},
            7
          ],
          "tasks_closed": true,
          "blocked_tasks": 2
        }
        """
        let feature = try decode(RoadmapFeature.self, from: featureJSON)
        XCTAssertEqual(feature.blockers.count, 1)
        XCTAssertEqual(feature.blockers.first?.id, "b1")
        XCTAssertEqual(feature.blockers.first?.openGate, true)
        XCTAssertEqual(feature.blockers.first?.waitingTaskKey, "HARN-12")
        XCTAssertTrue(feature.tasksClosed)
        XCTAssertEqual(feature.blockedTasks, 2)
        let bareFeature = try decode(RoadmapFeature.self, from: "{\"id\": \"f2\"}")
        XCTAssertEqual(bareFeature.blockers, [])
        XCTAssertFalse(bareFeature.tasksClosed)
        XCTAssertEqual(bareFeature.blockedTasks, 0)

        let chainFeature = try decode(
            RoadmapFeature.self,
            from: "{\"id\": \"f3\", \"blockers\": [{\"id\": \"b2\", \"via_blocker_id\": \"b1\"}, {\"id\": \"b3\", \"via_blocker_id\": \"\"}]}"
        )
        XCTAssertEqual(chainFeature.blockers.map(\.viaBlockerId), ["b1", nil])

        let roadmap = try decode(ProjectRoadmap.self, from: """
        {"epics": [{"id": "e1", "features": []}, {"id": "e2"}],
         "unplaced": [{"id": "u1", "status": "running",
                       "blockers": [{"id": "b2", "via_blocker_id": "b1"}]},
                      {"status": "running"}]}
        """)
        XCTAssertEqual(roadmap.epics.map(\.id), ["e1", "e2"])
        XCTAssertEqual(roadmap.unplaced.map(\.id), ["u1"])
        XCTAssertEqual(roadmap.unplaced.first?.blockers.first?.viaBlockerId, "b1")
        XCTAssertEqual(try decode(ProjectRoadmap.self, from: "{\"epics\": []}").unplaced, [])

        let taskJSON = """
        {"id": "t1", "key": "HARN-20", "title": "Task", "status": "running",
         "outcome": "done", "parent_id": "f1", "rank": 2}
        """
        let task = try decode(RoadmapTask.self, from: taskJSON)
        XCTAssertEqual(task.parentId, "f1")
        XCTAssertEqual(task.rank, 2)
        XCTAssertTrue(task.isDone)
        XCTAssertTrue(task.isCounted)
        let page = try decode(RoadmapTaskPage.self, from: "{\"items\": [\(taskJSON), 5], \"total\": 2}")
        XCTAssertEqual(page.items.map(\.id), ["t1"])
        XCTAssertEqual(page.total, 2)

        let stateWithBlock = """
        {
          "paused": false,
          "autopilot": {
            "gate_mode": "act",
            "epics": [
              {"id": "e1", "key": "HARN-1", "project_key": "HARN", "title": "One", "running": 2, "decisions": 5},
              {"id": "e2", "key": "HARN-2", "project_key": "HARN", "title": "Two", "running": 0, "decisions": 1}
            ]
          }
        }
        """
        let withBlock = try decode(DaemonStateSummary.self, from: stateWithBlock)
        XCTAssertEqual(withBlock.autopilot?.gateMode, "act")
        XCTAssertEqual(withBlock.autopilot?.epics.count, 2)
        XCTAssertEqual(withBlock.autopilot?.epics.first?.projectKey, "HARN")
        XCTAssertEqual(withBlock.autopilot?.epics.first?.running, 2)
        XCTAssertEqual(withBlock.autopilot?.stripTitle, "Autopilot: HARN-1, HARN-2")
        XCTAssertEqual(withBlock.autopilot?.stripMeta, "2 running · 5 decisions · Gate: Act")

        let withNull = try decode(
            DaemonStateSummary.self,
            from: "{\"paused\": false, \"autopilot\": null}"
        )
        XCTAssertNil(withNull.autopilot)
        let withoutKey = try decode(DaemonStateSummary.self, from: "{\"paused\": false}")
        XCTAssertNil(withoutKey.autopilot)

        let trackerJSON = """
        [
          {"id": "p1", "level": "project", "key": "HARN", "title": "Project", "tracker": "native"},
          {"id": "p2", "level": "project", "key": "PL", "title": "Plane"},
          {"id": "e1", "level": "epic", "key": "HARN-1", "title": "Epic", "epic_mode": "autopilot"},
          {"id": "e2", "level": "epic", "key": "HARN-2", "title": "Epic two"}
        ]
        """
        let items = try decode([TrackerItem].self, from: trackerJSON)
        XCTAssertEqual(items[0].tracker, "native")
        XCTAssertNil(items[0].epicMode)
        XCTAssertNil(items[1].tracker)
        XCTAssertEqual(items[2].epicMode, .autopilot)
        XCTAssertNil(items[2].tracker)
        XCTAssertNil(items[3].tracker)
        XCTAssertNil(items[3].epicMode)

        let options = try decode(
            CodingChatOptions.self,
            from: "{\"harnesses\": [], \"default_harness\": \"claude\", \"default_model\": \"m\", \"default_effort\": \"high\"}"
        )
        XCTAssertEqual(options.defaultHarness, "claude")
        XCTAssertEqual(options.defaultModel, "m")
        XCTAssertEqual(options.defaultEffort, "high")
    }

    func testRoadmapTasksGroupCountedTasksByFeature() throws {
        let tasks = [
            RoadmapTask(id: "t1", outcome: "done", parentId: "f1", rank: 2),
            RoadmapTask(id: "t2", status: "awaiting_consolidation", parentId: "f1", rank: 1),
            RoadmapTask(id: "t3", status: "open", parentId: "f1", rank: 3),
            RoadmapTask(id: "t4", outcome: "cancelled", parentId: "f1", rank: 4),
            RoadmapTask(id: "t5", rank: 5),
        ]
        XCTAssertEqual(RoadmapTasks.byFeature(tasks).mapValues { $0.map(\.id) }, ["f1": ["t2", "t1", "t3"]])
        XCTAssertEqual(
            RoadmapTasks.counts(tasks),
            ["f1": RoadmapTaskCount(done: 2, total: 3)]
        )
    }

    func testDecodesTicketItemWithValidAndMalformedLinks() throws {
        let item = try decode(
            TicketItem.self,
            from: """
            {
              "id": "i1", "level": "feature", "key": "CND-2", "title": "Ship it",
              "status": "waiting_on_you", "goal": "Goal text", "parent_id": "e1",
              "links": [
                {"from_item_id": "b1", "to_item_id": "i1", "kind": "blocks"},
                {"from_item_id": "b2"}
              ]
            }
            """
        )
        XCTAssertEqual(item.status, .waitingOnYou)
        XCTAssertEqual(item.parentId, "e1")
        XCTAssertEqual(item.links, [TicketLink(fromItemId: "b1", toItemId: "i1", kind: "blocks")])

        let bare = try decode(TicketItem.self, from: "{\"id\": \"i2\", \"status\": \"done\"}")
        XCTAssertEqual(bare.links, [])
        XCTAssertEqual(bare.title, "")
        XCTAssertNil(bare.parentId)

        XCTAssertThrowsError(try decode(TicketItem.self, from: "{\"key\": \"CND-9\"}"))
    }
}
