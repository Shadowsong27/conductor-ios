import UIKit
import XCTest

/// Starts the app with fixture data and captures the key screens as named PNG files.
/// The CI job sets SNAPSHOT_DIR and uploads the folder. Each test starts the app once.
final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testNotionLightScreens() throws {
        try captureScreens(
            theme: "notion-light",
            launchArguments: ["-theme.mode", "light", "-theme.light", "notion-light"],
            tapNord: false
        )
    }

    func testCatppuccinFrappeScreensAndNordSwitch() throws {
        try captureScreens(
            theme: "catppuccin-frappe",
            launchArguments: ["-theme.mode", "dark", "-theme.dark", "catppuccin-frappe"],
            tapNord: true
        )
    }

    private func captureScreens(theme: String, launchArguments: [String], tapNord: Bool) throws {
        guard let directory = snapshotDirectory() else {
            XCTFail("SNAPSHOT_DIR is not set; the screenshots have nowhere to go")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-fixtures"] + launchArguments
        app.launch()

        // Code: Chats, the Existing sheet, Terminals, then back to Chats.
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20), "Code chats fixture is missing")
        capture("code-chats", theme: theme, into: directory)

        let resumeExisting = app.buttons["↺ Resume Existing"].firstMatch
        XCTAssertTrue(resumeExisting.waitForExistence(timeout: 20), "Resume Existing button is missing")
        resumeExisting.tap()
        let existingSegment = app.buttons["Existing"].firstMatch
        XCTAssertTrue(existingSegment.waitForExistence(timeout: 20), "Existing segment is missing")
        waitForSelected(existingSegment)
        XCTAssertTrue(
            app.staticTexts["Refresh shared HUD chrome"].firstMatch.waitForExistence(timeout: 20),
            "External coding session fixture is missing"
        )
        capture("code-sheet-existing", theme: theme, into: directory)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))

        app.buttons["＋ New Chat"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Model"].firstMatch.waitForExistence(timeout: 20), "New chat Model trigger is missing")
        capture("code-sheet-new", theme: theme, into: directory)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))

        app.buttons["Terminals"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Build shell"].waitForExistence(timeout: 20), "Terminals fixture is missing")
        XCTAssertTrue(app.staticTexts["default"].waitForExistence(timeout: 20), "herdr session row is missing")
        XCTAssertTrue(app.staticTexts["mosh-trial"].waitForExistence(timeout: 20), "Second herdr session row is missing")
        XCTAssertTrue(app.staticTexts["hexline-delivery"].waitForExistence(timeout: 20), "tmux session row is missing")
        XCTAssertTrue(app.staticTexts["herdr"].firstMatch.waitForExistence(timeout: 5), "herdr badge is missing")
        XCTAssertTrue(app.staticTexts["tmux"].firstMatch.waitForExistence(timeout: 5), "tmux badge is missing")
        capture("code-terminals", theme: theme, into: directory)

        // A discovered session carries the source badge, the widest toolbar case.
        let sessionRow = app.staticTexts["hexline-delivery"].firstMatch
        let attach = app.buttons.matching(NSPredicate(format: "label == %@", "Attach"))
            .allElementsBoundByIndex
            .first { abs($0.frame.midY - sessionRow.frame.midY) < 22 }
        XCTAssertNotNil(attach, "Attach button for hexline-delivery is missing")
        attach?.tap()
        let terminalMode = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Terminal mode"))
            .firstMatch
        XCTAssertTrue(terminalMode.waitForExistence(timeout: 20), "Terminal mode toggle is missing")
        XCTAssertTrue(app.buttons["Peek"].firstMatch.waitForExistence(timeout: 20), "Peek segment is missing")
        XCTAssertTrue(app.buttons["Fit"].firstMatch.waitForExistence(timeout: 20), "Fit segment is missing")
        XCTAssertTrue(app.navigationBars.staticTexts["tmux"].waitForExistence(timeout: 20), "Source badge is missing")
        capture("terminal-screen", theme: theme, into: directory)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(waitForDisappearance(terminalMode, timeout: 20), "Terminal screen must close")
        XCTAssertTrue(app.staticTexts["Build shell"].waitForExistence(timeout: 20), "Terminals list must return")

        app.buttons["Chats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))
        app.staticTexts["Fix the build"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["A test expects an old colour. I changed the test and the build passes."]
            .waitForExistence(timeout: 20), "Coding thread fixture is missing")
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertFalse(settingsTab.exists && settingsTab.isHittable, "The coding thread must hide the tab bar")
        capture("coding-thread", theme: theme, into: directory)

        let composer = app.descendants(matching: .any)
            .matching(identifier: "coding-composer")
            .firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "Composer field is missing")
        composer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Keyboard must show while the composer has focus")
        tapVisible(
            app.staticTexts["A test expects an old colour. I changed the test and the build passes."].firstMatch,
            "Transcript message"
        )
        XCTAssertTrue(
            waitForDisappearance(app.keyboards.firstMatch, timeout: 5),
            "Tapping the transcript must dismiss the keyboard"
        )

        composer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Keyboard must show again before the swipe check")
        dragTranscriptDownIntoKeyboard(app, transcriptId: "coding-transcript")
        XCTAssertTrue(
            waitForDisappearance(app.keyboards.firstMatch, timeout: 5),
            "Dragging the transcript down must dismiss the keyboard"
        )

        let modelTrigger = app.buttons["Model"].firstMatch
        XCTAssertTrue(modelTrigger.waitForExistence(timeout: 10), "Model trigger is missing")
        modelTrigger.tap()
        let modelSheet = app.descendants(matching: .any).matching(identifier: "chat-picker-model").firstMatch
        XCTAssertTrue(modelSheet.waitForExistence(timeout: 10), "Model sheet is missing")
        XCTAssertTrue(
            app.staticTexts["Switching model drops the prompt cache on your next message."].waitForExistence(timeout: 10),
            "Model sheet cache note is missing"
        )
        capture("coding-model-sheet", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(modelSheet), "Model sheet must dismiss")

        let effortTrigger = app.buttons["Effort"].firstMatch
        XCTAssertTrue(effortTrigger.waitForExistence(timeout: 10), "Effort trigger is missing")
        effortTrigger.tap()
        let effortSheet = app.descendants(matching: .any).matching(identifier: "chat-picker-effort").firstMatch
        XCTAssertTrue(effortSheet.waitForExistence(timeout: 10), "Effort sheet is missing")
        XCTAssertTrue(
            app.staticTexts["Changing effort keeps the prompt cache. Applies from your next message."].waitForExistence(timeout: 10),
            "Effort sheet cache note is missing"
        )
        capture("coding-effort-sheet", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(effortSheet), "Effort sheet must dismiss")

        let contextPill = app.buttons["Context"]
        XCTAssertTrue(contextPill.waitForExistence(timeout: 10), "Context pill is missing")
        contextPill.tap()
        XCTAssertTrue(
            app.buttons["Compact context"].waitForExistence(timeout: 10),
            "Context sheet is missing"
        )
        capture("coding-context-sheet", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(
            waitForDisappearance(app.buttons["Compact context"]),
            "Context sheet must dismiss"
        )

        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(app.staticTexts["Review the release notes"].waitForExistence(timeout: 20), "Running chat fixture is missing")
        app.staticTexts["Review the release notes"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Working · 5 tool calls"].waitForExistence(timeout: 20),
            "Live status row is missing"
        )
        assertComposerTriggerLayout(app)
        capture("coding-thread-live", theme: theme, into: directory)

        let liveGroupCollapsed = app.buttons["5 steps · 4 done, 1 running, collapsed"]
        XCTAssertTrue(liveGroupCollapsed.waitForExistence(timeout: 10), "Live tool group is missing")
        liveGroupCollapsed.tap()
        let firstRead = app.buttons["read_file, ChatPicker.swift, collapsed"]
        XCTAssertTrue(firstRead.waitForExistence(timeout: 10), "First read_file row is missing")
        firstRead.tap()
        capture("coding-tool-detail", theme: theme, into: directory)
        let liveGroupExpanded = app.buttons["5 steps · 4 done, 1 running, expanded"]
        XCTAssertTrue(liveGroupExpanded.waitForExistence(timeout: 10), "Opened tool group is missing")
        liveGroupExpanded.tap()
        XCTAssertTrue(
            app.buttons["5 steps · 4 done, 1 running, collapsed"].waitForExistence(timeout: 10),
            "Live tool group must close again"
        )

        let liveComposer = app.descendants(matching: .any)
            .matching(identifier: "coding-composer")
            .firstMatch
        XCTAssertTrue(liveComposer.waitForExistence(timeout: 10), "Composer field is missing")
        liveComposer.tap()
        liveComposer.typeText("Also capture the Settings theme picker in both Light and Dark.")
        let sendButton = app.buttons["Send"]
        XCTAssertTrue(sendButton.waitForExistence(timeout: 10), "Send button is missing")
        sendButton.tap()
        XCTAssertTrue(app.staticTexts["QUEUED"].waitForExistence(timeout: 20), "Queued card is missing")
        capture("coding-thread-queued", theme: theme, into: directory)

        // Dismiss the keyboard by a transcript tap first, so Edit's focus is tested on its own.
        tapVisible(app.staticTexts["Working · 5 tool calls"].firstMatch, "Live status row")
        XCTAssertTrue(
            waitForDisappearance(app.keyboards.firstMatch, timeout: 5),
            "Tapping the transcript must dismiss the keyboard before Edit"
        )

        let editQueued = app.buttons["Edit queued message"].firstMatch
        XCTAssertTrue(editQueued.waitForExistence(timeout: 10), "Edit queued message is missing")
        editQueued.tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["QUEUED"]), "Edit must take the message out of the queue")
        let editedComposer = app.descendants(matching: .any)
            .matching(identifier: "coding-composer")
            .firstMatch
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Edit must focus the composer without a tap on it")
        let editedValue = editedComposer.value as? String ?? ""
        XCTAssertTrue(
            editedValue.contains("Also capture the Settings theme picker"),
            "Edited text must return to the composer"
        )
        capture("coding-queue-edited", theme: theme, into: directory)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(
            app.staticTexts["Debug Conductor chat session 3"].firstMatch.waitForExistence(timeout: 20),
            "Resumed chat row is missing"
        )
        app.staticTexts["Debug Conductor chat session 3"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Imported external history · 2 messages"].waitForExistence(timeout: 20),
            "Resumed thread imported history divider is missing"
        )
        XCTAssertTrue(
            app.staticTexts["Resumed in Conductor Coding Chat"].waitForExistence(timeout: 20),
            "Resumed thread live divider is missing"
        )
        capture("coding-thread-resumed", theme: theme, into: directory)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Desk, Conductor and Runs.
        app.tabBars.buttons["Desk"].tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))
        XCTAssertTrue(
            app.staticTexts["2 open"].firstMatch.waitForExistence(timeout: 20),
            "Desk open-count pill is missing"
        )
        let deskStrip = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "Open chat"))
            .firstMatch
        XCTAssertTrue(
            deskStrip.waitForExistence(timeout: 20),
            "Desk Autopilot strip is missing"
        )
        capture("desk", theme: theme, into: directory)

        app.tabBars.buttons["Conductor"].tap()
        XCTAssertTrue(app.navigationBars["Conductor"].waitForExistence(timeout: 20))
        XCTAssertTrue(
            app.staticTexts["Conductor iOS UX Overhaul"].firstMatch.waitForExistence(timeout: 20),
            "Epic Chats fixture is missing"
        )
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "replied"))
                .firstMatch
                .waitForExistence(timeout: 20),
            "Epic reply age is missing"
        )
        capture("conductor", theme: theme, into: directory)

        // Needs you keeps only the epic with waiting decisions (no chat sections).
        let needsYouChip = app.buttons["epic-filter-needsYou"].firstMatch
        XCTAssertTrue(needsYouChip.waitForExistence(timeout: 20), "Needs-you filter chip is missing")
        XCTAssertTrue(
            app.buttons
                .matching(NSPredicate(format: "label CONTAINS %@", "3 decisions waiting on you"))
                .firstMatch
                .waitForExistence(timeout: 20),
            "Waiting decision count for the Conductor row is missing"
        )
        needsYouChip.tap()
        XCTAssertTrue(
            app.staticTexts["Conductor iOS UX Overhaul"].firstMatch.waitForExistence(timeout: 20),
            "Needs-you list must keep CND-4897"
        )
        XCTAssertFalse(
            app.staticTexts["Core Seam Hardening & RSI v2"].firstMatch.exists,
            "Needs-you list must hide CND-4970"
        )
        capture("conductor-needs-you", theme: theme, into: directory)
        app.buttons["epic-filter-all"].firstMatch.tap()

        app.tabBars.buttons["Runs"].tap()
        XCTAssertTrue(app.staticTexts["CND-101"].waitForExistence(timeout: 20), "Runs fixture is missing")
        capture("runs", theme: theme, into: directory)

        // Settings: the tab bar has exactly five tabs.
        XCTAssertEqual(app.tabBars.buttons.count, 5, "The tab bar must have five tabs")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(text("Appearance", in: app).waitForExistence(timeout: 20))
        capture("settings-appearance", theme: theme, into: directory)

        if tapNord {
            // Tapping Nord in Settings must select the row and repaint the app at once.
            let nord = app.buttons["Nord"].firstMatch
            scrollTo(nord, in: app)
            nord.tap()
            waitForSelected(nord)
        }
        let changeServer = app.buttons["Change server"].firstMatch
        scrollTo(changeServer, in: app)
        XCTAssertTrue(changeServer.waitForExistence(timeout: 20))
        capture("settings-connection", theme: theme, into: directory)

        if tapNord {
            app.tabBars.buttons["Code"].tap()
            XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))
            capture("switched-nord-code-chats", theme: theme, into: directory)
        }
    }

    func testNotionLightEpicScreens() throws {
        try captureEpicScreens(
            theme: "notion-light",
            launchArguments: ["-theme.mode", "light", "-theme.light", "notion-light"]
        )
    }

    func testCatppuccinFrappeEpicScreens() throws {
        try captureEpicScreens(
            theme: "catppuccin-frappe",
            launchArguments: ["-theme.mode", "dark", "-theme.dark", "catppuccin-frappe"]
        )
    }

    private func captureEpicScreens(theme: String, launchArguments: [String]) throws {
        guard let directory = snapshotDirectory() else {
            XCTFail("SNAPSHOT_DIR is not set; the screenshots have nowhere to go")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-fixtures"] + launchArguments
        app.launch()

        let replyPredicate = NSPredicate(format: "label CONTAINS %@", "All 4 iOS overhaul waves")
        let liveRowPredicate = NSPredicate(format: "label BEGINSWITH %@", "Autopilot is replying")

        // Conductor tab -> the idle epic.
        app.tabBars.buttons["Conductor"].tap()
        XCTAssertTrue(app.navigationBars["Conductor"].waitForExistence(timeout: 20))
        let epicTitle = app.staticTexts["Conductor iOS UX Overhaul"].firstMatch
        XCTAssertTrue(epicTitle.waitForExistence(timeout: 20), "Epic Chats fixture is missing")
        epicTitle.tap()
        XCTAssertTrue(
            app.staticTexts.matching(replyPredicate).firstMatch.waitForExistence(timeout: 20),
            "Epic reply is missing"
        )
        XCTAssertTrue(
            app.buttons["Override"].firstMatch.waitForExistence(timeout: 10),
            "Answer card Override button is missing"
        )
        XCTAssertTrue(
            app.buttons["Promote"].firstMatch.waitForExistence(timeout: 10),
            "Answer card Promote button is missing"
        )
        XCTAssertTrue(
            app.buttons["Show more"].firstMatch.waitForExistence(timeout: 10),
            "Answer card Show more button is missing"
        )
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertFalse(settingsTab.exists && settingsTab.isHittable, "The epic chat must hide the tab bar")
        // The decision store loads after the chat; wait for the badged Inbox button so the badge is in the shot.
        let inboxButton = app.buttons["3 decisions waiting on you for CND-4897"].firstMatch
        XCTAssertTrue(
            inboxButton.waitForExistence(timeout: 10),
            "Inbox button with badge 3 is missing"
        )
        capture("epic-chat", theme: theme, into: directory)

        // Quick-View: Inbox sheet, Desk decision, ticket breadcrumb and ticket chip.
        tapVisible(inboxButton, "Inbox button with badge 3")
        XCTAssertTrue(
            app.buttons["Open all on Desk ↗"].firstMatch.waitForExistence(timeout: 10),
            "Inbox sheet is missing"
        )
        capture("epic-inbox-sheet", theme: theme, into: directory)

        tapVisible(app.buttons.matching(identifier: "epic-inbox-row").firstMatch, "Inbox decision row")
        XCTAssertTrue(
            app.buttons["Send answer"].firstMatch.waitForExistence(timeout: 10),
            "Desk Quick-View is missing"
        )
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Why #1:")).firstMatch.exists,
            "Why #1 is missing"
        )
        capture("epic-desk-quickview", theme: theme, into: directory)

        tapVisible(app.buttons["qv-crumb-CND-4897"].firstMatch, "Epic breadcrumb")
        XCTAssertTrue(
            app.staticTexts["GOAL"].firstMatch.waitForExistence(timeout: 10),
            "Epic Ticket Quick-View is missing"
        )
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Parent ›")).firstMatch.exists,
            "An epic has no parent crumb"
        )
        app.buttons["‹ Back"].firstMatch.tap()
        XCTAssertTrue(
            app.buttons["Send answer"].firstMatch.waitForExistence(timeout: 10),
            "Back must return to the Desk Quick-View"
        )
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(
            waitForDisappearance(app.buttons["Open all on Desk ↗"].firstMatch),
            "Quick-View sheet must close"
        )

        // The chip is a link run inside the reply's single SwiftUI Text, so XCUITest does not expose
        // it as a Link element labelled "CND-4911". The chip is the last line of that reply, at its
        // leading edge, so tap there by position.
        let ticketReply = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "CND-4911 still waits"))
            .firstMatch
        XCTAssertTrue(
            ticketReply.waitForExistence(timeout: 10),
            "CND-4911 ticket reply is missing"
        )
        XCTAssertTrue(ticketReply.isHittable, "CND-4911 ticket reply must be hittable")
        ticketReply.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1))
            .withOffset(CGVector(dx: 12, dy: -10))
            .tap()
        XCTAssertTrue(
            app.staticTexts["after CND-4910"].firstMatch.waitForExistence(timeout: 10),
            "Ticket Quick-View blocker is missing"
        )
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Tap to answer ›")).firstMatch.exists,
            "Ticket Quick-View linked decision is missing"
        )
        capture("epic-ticket-quickview", theme: theme, into: directory)
        app.buttons["Close"].firstMatch.tap()

        let epicComposer = app.descendants(matching: .any)
            .matching(identifier: "epic-composer")
            .firstMatch
        XCTAssertTrue(epicComposer.waitForExistence(timeout: 10), "Epic composer field is missing")
        epicComposer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Keyboard must show while the epic composer has focus")
        // Tap blank transcript margin: the reply's first paragraph can scroll out of view while the keyboard is up.
        let transcript = app.scrollViews["epic-transcript"].firstMatch
        XCTAssertTrue(transcript.waitForExistence(timeout: 10), "Epic transcript is missing")
        transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.3)).tap()
        XCTAssertTrue(
            waitForDisappearance(app.keyboards.firstMatch, timeout: 5),
            "Tapping the epic transcript must dismiss the keyboard"
        )

        epicComposer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "Keyboard must show again before the epic swipe check")
        dragTranscriptDownIntoKeyboard(app, transcriptId: "epic-transcript")
        XCTAssertTrue(
            waitForDisappearance(app.keyboards.firstMatch, timeout: 5),
            "Dragging the epic transcript down must dismiss the keyboard"
        )

        let epicModelTrigger = app.buttons["Model"].firstMatch
        XCTAssertTrue(epicModelTrigger.waitForExistence(timeout: 10), "Epic model trigger is missing")
        epicModelTrigger.tap()
        let epicModelSheet = app.descendants(matching: .any).matching(identifier: "chat-picker-model").firstMatch
        XCTAssertTrue(epicModelSheet.waitForExistence(timeout: 10), "Epic model sheet is missing")
        XCTAssertTrue(app.staticTexts["CODEX"].firstMatch.waitForExistence(timeout: 10), "Epic model sheet is not grouped by harness")
        capture("epic-model-sheet", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(epicModelSheet), "Epic model sheet must dismiss")

        // Brief & Log: Policy, then Decisions.
        app.buttons["Brief and log"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["North-Star Brief"].firstMatch.waitForExistence(timeout: 10),
            "Brief policy tab is missing"
        )
        XCTAssertTrue(
            app.staticTexts["required"].firstMatch.waitForExistence(timeout: 10),
            "Policy tiles are missing"
        )
        XCTAssertTrue(app.staticTexts["Guardrails (5)"].firstMatch.exists)
        capture("epic-brief-policy", theme: theme, into: directory)

        let decisionsTab = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Decisions"))
            .firstMatch
        XCTAssertTrue(decisionsTab.waitForExistence(timeout: 10), "Decisions tab is missing")
        decisionsTab.tap()
        XCTAssertTrue(
            app.staticTexts["#D-5 · CND-4948 Finish as is"].firstMatch
                .waitForExistence(timeout: 10),
            "Decision row is missing"
        )
        XCTAssertTrue(app.staticTexts["active"].firstMatch.exists, "Active pill is missing")
        capture("epic-brief-decisions", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(
            waitForDisappearance(app.staticTexts["#D-5 · CND-4948 Finish as is"]),
            "Brief sheet must dismiss"
        )

        // Override from the answer card opens the reason field.
        app.buttons["Override"].firstMatch.tap()
        let confirmOverride = app.buttons["Confirm Override"].firstMatch
        XCTAssertTrue(confirmOverride.waitForExistence(timeout: 10), "Override form is missing")
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(identifier: "decision-reason-field")
                .firstMatch
                .exists,
            "Reason field is missing"
        )
        XCTAssertFalse(confirmOverride.isEnabled, "Confirm Override must be disabled while blank")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(confirmOverride), "Override sheet must dismiss")

        // Sessions and the closed session.
        app.buttons["Sessions"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Autopilot Sessions"].firstMatch.waitForExistence(timeout: 10),
            "Sessions sheet is missing"
        )
        XCTAssertTrue(
            app.staticTexts["Session #2 · Wave 4 iOS push"].firstMatch.exists,
            "Open session card is missing"
        )
        XCTAssertTrue(
            app.staticTexts["Session #1 · Theme parity & policy guards"].firstMatch.exists,
            "Closed session card is missing"
        )
        capture("epic-sessions", theme: theme, into: directory)
        app.staticTexts["Session #1 · Theme parity & policy guards"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Past session #1 · closed · 22 turns"].firstMatch
                .waitForExistence(timeout: 20),
            "Past session banner is missing"
        )
        XCTAssertTrue(
            app.buttons["Open active session"].firstMatch.waitForExistence(timeout: 10),
            "Locked composer is missing"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)
                .matching(identifier: "epic-composer")
                .firstMatch
                .exists,
            "The past session must not show the message field"
        )
        XCTAssertTrue(
            app.buttons["Override"].firstMatch.waitForExistence(timeout: 10),
            "Past session action card is missing"
        )
        capture("epic-chat-past", theme: theme, into: directory)
        app.buttons["Open active"].firstMatch.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(identifier: "epic-composer")
                .firstMatch
                .waitForExistence(timeout: 20),
            "Open active must bring the composer back"
        )

        // Desk strip opens the first epic of the block.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Conductor"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Desk"].tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))
        let openChat = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "Open chat"))
            .firstMatch
        XCTAssertTrue(openChat.waitForExistence(timeout: 20), "Desk Autopilot strip is missing")
        openChat.tap()
        XCTAssertTrue(
            app.staticTexts.matching(replyPredicate).firstMatch.waitForExistence(timeout: 20),
            "Desk strip must open the first epic chat"
        )

        // The pushed epic chat hides the tab bar: go back to the Desk first.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))

        // Runs -> Roadmap: switcher, running badge, mode headers and the waiting Chat badge.
        app.tabBars.buttons["Runs"].tap()
        XCTAssertTrue(app.navigationBars["Runs"].waitForExistence(timeout: 20))
        app.buttons["Roadmap"].firstMatch.tap()
        XCTAssertTrue(
            app.buttons["roadmap-project-switcher"].waitForExistence(timeout: 20),
            "Roadmap project switcher is missing"
        )
        XCTAssertTrue(
            app.staticTexts["6 running"].firstMatch.waitForExistence(timeout: 20),
            "Roadmap running badge is missing"
        )
        for header in ["Autopilot", "Standard", "Paused"] {
            XCTAssertTrue(
                app.staticTexts[header].firstMatch.waitForExistence(timeout: 20),
                "Roadmap header \(header) is missing"
            )
        }
        let unplacedHeader = app.staticTexts["Unplaced / Intake"].firstMatch
        scrollTo(unplacedHeader, in: app)
        XCTAssertTrue(unplacedHeader.exists, "Roadmap Unplaced / Intake header is missing")
        XCTAssertTrue(
            app.buttons
                .matching(NSPredicate(format: "label CONTAINS %@", "3 decisions waiting on you"))
                .firstMatch
                .waitForExistence(timeout: 20),
            "Roadmap Chat badge 3 is missing"
        )
        capture("roadmap", theme: theme, into: directory)

        // Expand CND-4912's three tasks.
        let tasksToggle = app.buttons["Show the 3 tasks of CND-4912"].firstMatch
        scrollTo(tasksToggle, in: app)
        tapVisible(tasksToggle, "Tasks toggle of CND-4912")
        XCTAssertTrue(
            app.staticTexts["CND-4922"].firstMatch.waitForExistence(timeout: 10),
            "Expanded tasks are missing"
        )
        capture("roadmap-tasks", theme: theme, into: directory)

        // A task row opens its Ticket Quick-View; dismiss it again.
        let taskRow = app.staticTexts["CND-4921"].firstMatch
        scrollTo(taskRow, in: app)
        tapVisible(taskRow, "Roadmap task row")
        XCTAssertTrue(
            app.sheets.staticTexts["CND-4921"].firstMatch.waitForExistence(timeout: 20),
            "Task Quick-View must show CND-4921"
        )
        app.sheets.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(
            waitForDisappearance(app.sheets.firstMatch),
            "Task Quick-View must dismiss"
        )

        // Chat on the running epic reaches the live chat.
        let roadmapChat = app.buttons["roadmap-chat-CND-4970"].firstMatch
        scrollTo(roadmapChat, in: app)
        tapVisible(roadmapChat, "Chat button of CND-4970")
        XCTAssertTrue(
            app.staticTexts.matching(liveRowPredicate).firstMatch.waitForExistence(timeout: 20),
            "Live status row is missing"
        )
        XCTAssertTrue(
            app.staticTexts["QUEUED"].firstMatch.waitForExistence(timeout: 10),
            "Queued card is missing"
        )
        XCTAssertTrue(
            app.buttons["Stop"].firstMatch.waitForExistence(timeout: 10),
            "Stop button is missing"
        )
        assertComposerTriggerLayout(app)
        capture("epic-chat-live", theme: theme, into: directory)
    }

    func testSystemModeFollowsDeviceAppearance() {
        let device = XCUIDevice.shared
        let originalAppearance = device.appearance
        defer { device.appearance = originalAppearance }
        device.appearance = .dark

        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-fixtures",
            "-theme.mode", "system",
            "-theme.light", "notion-light",
            "-theme.dark", "catppuccin-frappe",
        ]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(text("Appearance", in: app).waitForExistence(timeout: 20))

        // In System mode on a dark phone the dark slot (Catppuccin Frappé) is the theme on screen.
        let frappe = app.buttons["Catppuccin Frappé"].firstMatch
        scrollTo(frappe, in: app)
        XCTAssertTrue(frappe.waitForExistence(timeout: 10))
        recoverLostAppearance(
            frappe,
            device: device,
            app: app,
            target: .dark,
            oldWindowAppearance: "light"
        )
        waitForSelected(frappe, context: selectionContext(device: device, app: app))

        // Switching the phone to light must pick up the light slot, not keep the previous theme.
        device.appearance = .light
        let notion = app.buttons["Notion Light"].firstMatch
        reveal(notion, in: app, swipingUp: false)
        XCTAssertTrue(notion.waitForExistence(timeout: 10))
        recoverLostAppearance(
            notion,
            device: device,
            app: app,
            target: .light,
            oldWindowAppearance: "dark"
        )
        waitForSelected(notion, context: selectionContext(device: device, app: app))
    }

    private func appearanceName(_ appearance: XCUIDevice.Appearance) -> String {
        switch appearance {
        case .light:
            return "light"
        case .dark:
            return "dark"
        default:
            return String(describing: appearance)
        }
    }

    func testUnselectedTabsRepaintNavigationBarsAfterThemeSwitch() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-fixtures",
            "-theme.mode", "light",
            "-theme.light", "notion-light",
        ]
        app.launch()

        // Make the Desk tab's bar exist under Notion Light, then return to Code.
        XCTAssertTrue(app.navigationBars["Code"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))
        XCTAssertGreaterThan(
            navigationBarLuminance("Code", in: app),
            180,
            "The Notion Light navigation bar should be light before the switch"
        )
        app.tabBars.buttons["Desk"].tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Code"].tap()
        XCTAssertTrue(app.navigationBars["Code"].waitForExistence(timeout: 20))

        // Select Dracula, a dark theme, in Settings.
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(text("Appearance", in: app).waitForExistence(timeout: 20))
        let dracula = app.buttons["Dracula"].firstMatch
        scrollTo(dracula, in: app)
        dracula.tap()
        waitForSelected(dracula)

        // The Code tab and the Desk tab that was out of the window must both have dark bars.
        app.tabBars.buttons["Code"].tap()
        XCTAssertTrue(app.navigationBars["Code"].waitForExistence(timeout: 20))
        XCTAssertLessThan(
            navigationBarLuminance("Code", in: app),
            100,
            "The Code navigation bar must be dark after switching to Dracula"
        )

        app.tabBars.buttons["Desk"].tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))
        XCTAssertLessThan(
            navigationBarLuminance("Desk", in: app),
            100,
            "The Desk navigation bar must be dark after switching to Dracula"
        )
    }

    /// Median luminance (0-255) of the pixels inside a navigation bar's frame. The median ignores
    /// the title, toolbar icons and status bar, so it reads the bar background.
    private func navigationBarLuminance(_ name: String, in app: XCUIApplication) -> Int {
        let screenshot = XCUIScreen.main.screenshot()
        let screen = screenshot.image
        guard let image = screen.cgImage, screen.size.width > 0, screen.size.height > 0 else {
            XCTFail("Could not read the screen for the \(name) navigation bar")
            return 255
        }
        let scale = CGFloat(image.width) / screen.size.width
        let frame = app.navigationBars[name].frame
        let wanted = CGRect(
            x: frame.minX * scale,
            y: frame.minY * scale,
            width: frame.width * scale,
            height: frame.height * scale
        ).integral
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let cropRect = wanted.intersection(bounds)
        guard !cropRect.isNull,
              cropRect.width >= 1,
              cropRect.height >= 1,
              let crop = image.cropping(to: cropRect) else {
            XCTFail("The \(name) navigation bar is outside the screenshot")
            return 255
        }

        let width = crop.width
        let height = crop.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else {
            XCTFail("Could not read the \(name) navigation bar pixels")
            return 255
        }

        var luminances: [Int] = []
        luminances.reserveCapacity((width / 2) * (height / 2))
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) {
                let offset = (y * width + x) * 4
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                luminances.append((299 * red + 587 * green + 114 * blue) / 1000)
            }
        }
        guard !luminances.isEmpty else { return 255 }
        luminances.sort()
        return luminances[luminances.count / 2]
    }

    private func text(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 12) {
        reveal(element, in: app, swipingUp: true, maxSwipes: maxSwipes)
    }

    private func reveal(
        _ element: XCUIElement,
        in app: XCUIApplication,
        swipingUp: Bool,
        maxSwipes: Int = 12
    ) {
        var swipes = 0
        while !(element.exists && element.isHittable), swipes < maxSwipes {
            if swipingUp {
                app.swipeUp()
            } else {
                app.swipeDown()
            }
            swipes += 1
        }
    }

    private func isSelected(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForSelected(
        _ element: XCUIElement,
        timeout: TimeInterval = 10,
        context: @autoclosure () -> String = ""
    ) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        guard result != .completed else { return }
        let detail = context()
        let message = detail.isEmpty ? "\(element) must be selected" : "\(element) must be selected; \(detail)"
        XCTAssertEqual(result, .completed, message)
    }

    /// When the Simulator did not deliver the appearance change to the app's window (case B),
    /// re-apply the device appearance once. The window-trait gate keeps this recovery from
    /// hiding an app that receives the new appearance but does not select the row.
    private func recoverLostAppearance(
        _ element: XCUIElement,
        device: XCUIDevice,
        app: XCUIApplication,
        target: XCUIDevice.Appearance,
        oldWindowAppearance: String
    ) {
        guard !isSelected(element, timeout: 10) else { return }
        guard windowAppearance(in: app) == oldWindowAppearance else {
            // The window already has the new style, so the app is slow or wrong. Fail now:
            // a second wait would turn the 10 second limit into 20 seconds and hide it.
            XCTFail("\(element) must be selected; \(selectionContext(device: device, app: app))")
            return
        }
        device.appearance = oppositeAppearance(of: target)
        Thread.sleep(forTimeInterval: 1.0)
        device.appearance = target
    }

    private func oppositeAppearance(of appearance: XCUIDevice.Appearance) -> XCUIDevice.Appearance {
        switch appearance {
        case .dark:
            return .light
        case .light:
            return .dark
        default:
            return appearance
        }
    }

    /// Reads the window's live UIKit interface style exposed by the app under `-ui-fixtures`.
    private func windowAppearance(in app: XCUIApplication) -> String? {
        let element = app.descendants(matching: .any)
            .matching(identifier: "window-appearance-style")
            .firstMatch
        guard element.exists else { return nil }
        return element.value as? String
    }

    private func selectionContext(device: XCUIDevice, app: XCUIApplication) -> String {
        "device.appearance=\(appearanceName(device.appearance)), window=\(windowAppearance(in: app) ?? "unknown")"
    }

    /// Asserts the element exists and is hittable, then taps it once.
    private func tapVisible(_ element: XCUIElement, _ missing: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(missing) is missing")
        XCTAssertTrue(element.isHittable, "\(missing) must be hittable")
        element.tap()
    }

    /// While a chat runs (Stop shown), the Model trigger sits 12 pt inside the composer card, and
    /// Model, Effort and Stop follow each other from left to right without overlap.
    private func assertComposerTriggerLayout(_ app: XCUIApplication) {
        let card = app.otherElements["chat-composer-card"].firstMatch
        let model = app.buttons["Model"].firstMatch
        let effort = app.buttons["Effort"].firstMatch
        let stop = app.buttons["Stop"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Composer card is missing")
        XCTAssertTrue(model.waitForExistence(timeout: 10), "Model trigger is missing")
        XCTAssertTrue(effort.waitForExistence(timeout: 10), "Effort trigger is missing")
        XCTAssertTrue(effort.isHittable, "Effort trigger must be hittable")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "Stop button is missing")
        XCTAssertEqual(
            model.frame.minX - card.frame.minX,
            12,
            accuracy: 1,
            "Model trigger must sit 12 pt inside the composer card"
        )
        XCTAssertLessThanOrEqual(model.frame.maxX, effort.frame.minX, "Model and Effort triggers overlap")
        XCTAssertLessThanOrEqual(effort.frame.maxX, stop.frame.minX, "Effort trigger overlaps Stop")
    }

    /// Drags from inside the transcript down to near the bottom of the screen. Interactive keyboard
    /// dismissal reacts only to a drag that travels down into the keyboard area.
    private func dragTranscriptDownIntoKeyboard(_ app: XCUIApplication, transcriptId: String) {
        let transcript = app.scrollViews[transcriptId].firstMatch
        XCTAssertTrue(transcript.waitForExistence(timeout: 10), "Transcript \(transcriptId) is missing")
        let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func capture(_ name: String, theme: String, into directory: URL) {
        let screenshot = XCUIScreen.main.screenshot()
        let file = directory.appendingPathComponent("\(theme)-\(name).png")
        do {
            try screenshot.pngRepresentation.write(to: file)
        } catch {
            XCTFail("Could not write \(file.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func snapshotDirectory() -> URL? {
        guard let path = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !path.isEmpty else {
            return nil
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
