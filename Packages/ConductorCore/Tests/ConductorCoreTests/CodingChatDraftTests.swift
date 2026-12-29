import Foundation
import XCTest
import ConductorCore

final class CodingChatDraftTests: XCTestCase {
    func testRequestFollowsWorkspaceWorktreeAndLabelModelRules() {
        var repository = CodingChatDraft(
            workspace: .repository(id: "repo-1"),
            worktree: true,
            mode: .build
        )
        XCTAssertTrue(repository.buildAvailable)
        XCTAssertEqual(
            repository.request,
            CodingChatCreate(
                harness: .claude,
                mode: .build,
                repoId: "repo-1",
                worktree: true
            )
        )

        repository.worktree = false
        XCTAssertFalse(repository.buildAvailable)
        XCTAssertEqual(
            repository.request,
            CodingChatCreate(
                harness: .claude,
                mode: .plan,
                repoId: "repo-1",
                worktree: false
            )
        )

        let newFolder = CodingChatDraft(workspace: .newFolder)
        XCTAssertTrue(newFolder.buildAvailable)
        XCTAssertEqual(
            newFolder.request,
            CodingChatCreate(harness: .claude, mode: .build)
        )

        let folder = CodingChatDraft(
            workspace: .folder(path: "  /tmp/work  "),
            mode: .build
        )
        XCTAssertTrue(folder.buildAvailable)
        XCTAssertEqual(
            folder.request,
            CodingChatCreate(harness: .claude, mode: .build, cwd: "/tmp/work")
        )

        XCTAssertNil(CodingChatDraft(workspace: .repository(id: nil)).request)
        XCTAssertNil(CodingChatDraft(workspace: .folder(path: "   ")).request)

        let blankLabel = CodingChatDraft(
            workspace: .newFolder,
            model: "   ",
            effort: "high",
            label: "   "
        )
        XCTAssertNil(blankLabel.request?.label)
        XCTAssertNil(blankLabel.request?.model)
        XCTAssertNil(blankLabel.request?.effort)

        let long = String(repeating: "a", count: 100)
        let longLabel = CodingChatDraft(
            workspace: .newFolder,
            label: "  \(long)  "
        )
        XCTAssertEqual(longLabel.request?.label, String(repeating: "a", count: 80))
    }

    func testNotReadyHarnessIsReplacedAndBlocksRequest() throws {
        let options = try ConductorJSON.decoder().decode(
            CodingChatOptions.self,
            from: Data("""
            {
              "harnesses": [
                {"harness": "claude", "chat_ready": false, "models": []},
                {
                  "harness": "agy",
                  "chat_ready": true,
                  "models": [{"model": "m-agy", "efforts": ["low"]}]
                },
                {"harness": "codex", "chat_ready": false, "models": []}
              ]
            }
            """.utf8)
        )
        var draft = CodingChatDraft(
            workspace: .repository(id: "repo-1"),
            options: options
        )
        XCTAssertFalse(draft.harnessReady)
        XCTAssertNil(draft.request)

        draft.selectReadyHarnessIfNeeded()
        XCTAssertEqual(draft.harness, .agy)
        XCTAssertTrue(draft.harnessReady)
        XCTAssertEqual(draft.request?.harness, .agy)

        let noneReady = try ConductorJSON.decoder().decode(
            CodingChatOptions.self,
            from: Data("""
            {
              "harnesses": [
                {"harness": "claude", "chat_ready": false, "models": []},
                {"harness": "codex", "chat_ready": false, "models": []}
              ]
            }
            """.utf8)
        )
        var blocked = CodingChatDraft(
            workspace: .repository(id: "repo-1"),
            options: noneReady
        )
        blocked.selectReadyHarnessIfNeeded()
        XCTAssertEqual(blocked.harness, .claude)
        XCTAssertFalse(blocked.harnessReady)
        XCTAssertNil(blocked.request)

        let omittedClaude = try ConductorJSON.decoder().decode(
            CodingChatOptions.self,
            from: Data("""
            {
              "harnesses": [
                {"harness": "agy", "chat_ready": true, "models": []}
              ]
            }
            """.utf8)
        )
        var omitted = CodingChatDraft(
            workspace: .repository(id: "repo-1"),
            options: omittedClaude
        )
        XCTAssertFalse(omitted.harnessReady)
        XCTAssertNil(omitted.request)
        omitted.selectReadyHarnessIfNeeded()
        XCTAssertEqual(omitted.harness, .agy)
    }

    func testSelectHarnessFolderModeAndEffortDefault() throws {
        let options = try ConductorJSON.decoder().decode(
            CodingChatOptions.self,
            from: Data(Fixtures.codingChatOptionsJSON.utf8)
        )
        var draft = CodingChatDraft(
            harness: .claude,
            workspace: .repository(id: "repo-1"),
            mode: .build,
            model: "m-claude",
            effort: "high",
            options: options
        )

        draft.selectHarness(.codex)
        XCTAssertEqual(draft.model, "")
        XCTAssertEqual(draft.effort, "")

        draft.selectHarness(.claude)
        draft.selectModel("m-claude")
        XCTAssertEqual(draft.model, "m-claude")
        XCTAssertEqual(draft.effort, "medium")

        draft.selectWorkspace(.folder(path: "/tmp/work"))
        XCTAssertEqual(draft.mode, .plan)
        XCTAssertEqual(draft.request?.mode, .plan)
        XCTAssertEqual(draft.request?.cwd, "/tmp/work")

        XCTAssertTrue(draft.worktree)
        draft.selectWorkspace(.repository(id: "repo-1"))
        XCTAssertEqual(draft.mode, .build)
        XCTAssertEqual(draft.request?.mode, .build)
    }
}
