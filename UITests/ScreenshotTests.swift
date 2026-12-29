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

        let hideKeyboard = app.buttons["Hide keyboard"]
        XCTAssertFalse(hideKeyboard.exists, "Hide keyboard must be hidden until the composer has focus")
        let composer = app.descendants(matching: .any)
            .matching(identifier: "coding-composer")
            .firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "Composer field is missing")
        composer.tap()
        XCTAssertTrue(hideKeyboard.waitForExistence(timeout: 10), "Hide keyboard must show while the composer has focus")
        hideKeyboard.tap()
        XCTAssertTrue(waitForDisappearance(hideKeyboard), "Hide keyboard must hide once the keyboard is dismissed")

        let modelPill = app.buttons["Model and effort"]
        XCTAssertTrue(modelPill.waitForExistence(timeout: 10), "Model pill is missing")
        modelPill.tap()
        XCTAssertTrue(app.staticTexts["Model & Effort"].waitForExistence(timeout: 10), "Model sheet is missing")
        capture("coding-model-sheet", theme: theme, into: directory)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(
            waitForDisappearance(app.staticTexts["Model & Effort"]),
            "Model sheet must dismiss"
        )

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
        XCTAssertTrue(app.staticTexts["Running Edit…"].waitForExistence(timeout: 20), "Live status row is missing")
        capture("coding-thread-live", theme: theme, into: directory)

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
        waitForSelected(frappe)

        // Switching the phone to light must pick up the light slot, not keep the previous theme.
        device.appearance = .light
        let notion = app.buttons["Notion Light"].firstMatch
        reveal(notion, in: app, swipingUp: false)
        XCTAssertTrue(notion.waitForExistence(timeout: 10))
        waitForSelected(notion)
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

    private func waitForSelected(_ element: XCUIElement, timeout: TimeInterval = 10) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(element) must be selected")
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
