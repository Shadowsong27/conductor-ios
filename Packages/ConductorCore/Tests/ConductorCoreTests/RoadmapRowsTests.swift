import XCTest
import ConductorCore

final class RoadmapRowsTests: XCTestCase {
    func testOpenAndFinishedFeaturesKeepServerOrder() {
        let epic = RoadmapEpic(id: "e1", features: [
            RoadmapFeature(id: "f1", status: "running"),
            RoadmapFeature(id: "f2", status: "running", outcome: "done"),
            RoadmapFeature(id: "f3", status: "running", outcome: "cancelled"),
        ])
        XCTAssertEqual(RoadmapRows.openFeatures(epic).map(\.id), ["f1"])
        XCTAssertEqual(RoadmapRows.finishedFeatures(epic).map(\.id), ["f2", "f3"])
    }

    func testBlockerChipsDedupeAndSkipChainAndTaskRows() {
        let feature = RoadmapFeature(id: "f1", blockers: [
            RoadmapBlocker(id: "b1", key: "CND-1"),
            RoadmapBlocker(id: "b1", key: "CND-1"),
            RoadmapBlocker(id: "b2", key: "CND-2", viaBlockerId: "b1"),
            RoadmapBlocker(id: "b3", key: "CND-3", waitingTaskId: "t1"),
            RoadmapBlocker(id: "abcdef1234"),
        ])
        XCTAssertEqual(RoadmapRows.blockerChips(feature), ["after CND-1", "after abcdef12"])
    }

    func testRunningCountAndOpenUnplacedAcrossEpicsAndUnplaced() {
        let roadmap = ProjectRoadmap(
            epics: [
                RoadmapEpic(id: "e1", features: [
                    RoadmapFeature(id: "a", status: "running"),
                    RoadmapFeature(id: "b", status: "done", outcome: "done"),
                ]),
                RoadmapEpic(id: "e2", features: [RoadmapFeature(id: "c", status: "in_progress")]),
            ],
            unplaced: [
                RoadmapFeature(id: "u1", status: "waiting_external"),
                RoadmapFeature(id: "u2", status: "running", outcome: "done"),
            ]
        )
        XCTAssertEqual(RoadmapRows.runningCount(roadmap), 3)
        XCTAssertEqual(RoadmapRows.openUnplaced(roadmap).map(\.id), ["u1"])
    }

    func testStatusPillsUseTheSharedRule() {
        XCTAssertEqual(RoadmapRows.featureStatus(RoadmapFeature(id: "f", status: "waiting_external")).label, "Running")
        XCTAssertEqual(RoadmapRows.featureStatus(RoadmapFeature(id: "f", status: "running", outcome: "done")).label, "Done")
        XCTAssertEqual(
            RoadmapRows.taskStatus(RoadmapTask(id: "t", status: "waiting_on_you")).tone,
            .warning
        )
    }

    func testLabelsPluralise() {
        XCTAssertEqual(RoadmapRows.tasksLabel(1), "1 task")
        XCTAssertEqual(RoadmapRows.tasksLabel(3), "3 tasks")
        XCTAssertEqual(RoadmapRows.doneLabel(2), "✓ 2 done")
    }
}
