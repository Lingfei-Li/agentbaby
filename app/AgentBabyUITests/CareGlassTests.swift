import XCTest

final class CareGlassTests: XCTestCase {
    @MainActor func testForestComposerAndReminder() {
        verifyGlass(forest: true)
    }

    @MainActor func testDuskComposerAndReminder() {
        verifyGlass(forest: false)
    }

    @MainActor private func verifyGlass(forest: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-nightAppearance", forest ? "YES" : "NO"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false
        let tabs = app.tabBars.buttons
        let theme = forest ? "Forest" : "Dusk"

        tabs["Settings"].tap()
        XCTAssertTrue(app.textFields["homeNote"].isHittable)
        attach(app, name: "\(theme) Settings composer")
        tabs["Timeline"].tap()
        XCTAssertTrue(app.textFields["homeNote"].isHittable)
        let reminder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "timelineReminder-")).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        XCTAssertTrue(reminder.label.contains("Next up"))
        XCTAssertFalse(reminder.label.contains("Sample"))
        attach(app, name: "\(theme) Timeline glass")
        reminder.tap()
        XCTAssertTrue(app.staticTexts["Sample event"].exists)
        app.buttons["Done"].tap()
        for name in ["Track", "Guide", "Memory"] {
            tabs[name].tap()
            XCTAssertTrue(app.textFields["homeNote"].isHittable)
        }
    }

    @MainActor private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
