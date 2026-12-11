import XCTest

final class ReminderSuggestionTests: XCTestCase {
    @MainActor
    func testSampleDecisionResetsAfterRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false

        let suggestion = openSampleSuggestions(in: app)
        XCTAssertTrue(suggestion.waitForExistence(timeout: 8))
        suggestion.tap()
        let decline = app.buttons["Decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 8))
        decline.tap()
        XCTAssertTrue(suggestion.waitForNonExistence(timeout: 5))

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()
        XCTAssertTrue(openSampleSuggestions(in: app).waitForExistence(timeout: 8))
    }

    @MainActor
    func testAcceptedReminderSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["More actions"].tap()
        app.buttons["Suggest a reminder"].tap()
        let review = app.buttons["Review suggestion"]
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        review.tap()
        let accept = app.buttons["Accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 8))
        accept.tap()
        app.terminate()

        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Data Inspector"].tap()
        app.buttons.containing(.staticText, identifier: "Database").firstMatch.tap()
        app.buttons.containing(.staticText, identifier: "Reminders").firstMatch.tap()
        app.buttons["inspectorRecord-0"].tap()
        XCTAssertTrue(app.staticTexts["inspectorRecordData"].label.contains("Review my care log"))
        app.navigationBars.buttons["Reminders"].tap()
        XCTAssertFalse(app.buttons["inspectorRecord-1"].exists)
    }

    @MainActor private func openSampleSuggestions(in app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons["Timeline"].tap()
        app.buttons["careCategory"].tap()
        app.buttons["Suggestions"].tap()
        let suggestion = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Pack my changing bag")).firstMatch
        if !suggestion.waitForExistence(timeout: 3) { app.buttons["Next period"].tap() }
        return suggestion
    }
}
