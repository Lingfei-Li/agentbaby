import XCTest

final class CareGlassTests: XCTestCase {
    @MainActor func testForestComposerAndReminder() {
        verifyGlass(forest: true)
    }

    @MainActor func testDuskComposerAndReminder() {
        verifyGlass(forest: false)
    }

    @MainActor func testTimelineBoundaryEventsRemainReachable() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false

        app.tabBars.buttons["Timeline"].tap()
        app.buttons["Sleep"].tap()
        let calendar = app.scrollViews["Hourly calendar"]
        let today = Date.now
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: today))
        let firstStart = try XCTUnwrap(Calendar.current.date(bySettingHour: 23, minute: 18, second: 0, of: yesterday))
        let lastStart = try XCTUnwrap(Calendar.current.date(bySettingHour: 23, minute: 56, second: 0, of: today))
        func nightSleep(start: Date) -> XCUIElement {
            let time = start.formatted(date: .omitted, time: .shortened)
            return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Night sleep · " + time)).firstMatch
        }

        let first = nightSleep(start: firstStart)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.navigationBars["Night sleep"].exists)
        app.buttons["Done"].tap()

        let last = nightSleep(start: lastStart)
        for _ in 0..<8 where !last.isHittable { calendar.swipeUp(velocity: .fast) }
        XCTAssertTrue(last.isHittable)
        last.tap()
        XCTAssertTrue(app.navigationBars["Night sleep"].exists)
    }

    @MainActor func testForestPushedPagesKeepTheme() {
        verifyPushedPages(forest: true)
    }

    @MainActor func testDuskPushedPagesKeepTheme() {
        verifyPushedPages(forest: false)
    }

    @MainActor func testBottleReviewControlsInBothThemes() {
        continueAfterFailure = false
        for forest in [true, false] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-nightAppearance", forest ? "YES" : "NO"]
            app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
            app.launch()
            app.buttons["More actions"].tap()
            app.buttons["Manual entry"].tap()
            app.buttons["Bottle"].tap()
            app.textFields["Amount"].tap()
            app.textFields["Amount"].typeText("0")
            app.buttons["Confirm entry"].tapAfterDismissingKeyboard(in: app)
            XCTAssertTrue(app.staticTexts["Enter an amount greater than zero."].waitForExistence(timeout: 3))
            attach(app, name: "\(forest ? "Forest" : "Dusk") bottle review validation")
            app.buttons["Close"].tap()
            XCTAssertTrue(app.buttons["Add details"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.buttons["Resume review"].exists)
            app.terminate()
        }
    }

    @MainActor private func verifyPushedPages(forest: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-nightAppearance", forest ? "YES" : "NO"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let theme = forest ? "Forest" : "Dusk"
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Account"].tap()
        XCTAssertTrue(app.textFields["Username"].exists)
        XCTAssertTrue(app.textFields["homeNote"].isHittable)
        attach(app, name: "\(theme) Account theme")
        app.navigationBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Data Inspector"].tap()
        XCTAssertTrue(app.buttons.containing(.staticText, identifier: "Database").firstMatch.exists)
        attach(app, name: "\(theme) Data Inspector theme")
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
        for name in ["Chat", "Guide", "Memory"] {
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
