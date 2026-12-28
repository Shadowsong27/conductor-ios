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

        // Code: Chats, then Terminals, then back to Chats.
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20), "Code chats fixture is missing")
        capture("code-chats", theme: theme, into: directory)

        app.buttons["Terminals"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Build shell"].waitForExistence(timeout: 20), "Terminals fixture is missing")
        capture("code-terminals", theme: theme, into: directory)

        app.buttons["Chats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fix the build"].waitForExistence(timeout: 20))
        app.staticTexts["Fix the build"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["A test expects an old colour. I changed the test and the build passes."]
            .waitForExistence(timeout: 20), "Coding thread fixture is missing")
        XCTAssertFalse(app.tabBars.buttons["Settings"].isHittable, "The coding thread must hide the tab bar")
        capture("coding-thread", theme: theme, into: directory)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Desk, Conductor and Runs.
        app.tabBars.buttons["Desk"].tap()
        XCTAssertTrue(app.navigationBars["Desk"].waitForExistence(timeout: 20))
        capture("desk", theme: theme, into: directory)

        app.tabBars.buttons["Conductor"].tap()
        XCTAssertTrue(app.navigationBars["Conductor"].waitForExistence(timeout: 20))
        capture("conductor", theme: theme, into: directory)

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

    func testSystemModeFollowsDeviceAppearance() {
        continueAfterFailure = true
        let device = XCUIDevice.shared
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
        if let directory = snapshotDirectory() {
            capture("debug-dark1", theme: "debug", into: directory)
        }
        device.appearance = .light
        Thread.sleep(forTimeInterval: 3)
        if let directory = snapshotDirectory() {
            capture("debug-light", theme: "debug", into: directory)
        }
        device.appearance = .dark
        Thread.sleep(forTimeInterval: 3)
        if let directory = snapshotDirectory() {
            capture("debug-dark2", theme: "debug", into: directory)
        }

        // In System mode on a dark phone the dark slot (Catppuccin Frappé) is the theme on screen.
        let frappe = app.buttons["Catppuccin Frappé"].firstMatch
        scrollTo(frappe, in: app)
        XCTAssertTrue(frappe.waitForExistence(timeout: 10))
        waitForSelected(frappe)

        // Switching the phone to light must pick up the light slot, not keep the previous theme.
        device.appearance = .light
        let notion = app.buttons["Notion Light"].firstMatch
        reveal(notion, in: app, swipingUp: false)
        XCTAssertTrue(notion.waitForExistence(timeout: 10))
        waitForSelected(notion)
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

    private func waitForSelected(_ element: XCUIElement, timeout: TimeInterval = 10) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(element) must be selected")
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
