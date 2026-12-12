import XCTest

final class ReminderSuggestionTests: XCTestCase {
    @MainActor
    func testGuidanceAndTentativeRemindersStayUnavailableAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-showSuggestions", "YES"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false

        verifyAvailability(in: app)
        app.tabBars.buttons["Track"].tap()
        let composer = app.textFields["homeNote"]
        composer.tap()
        XCTAssertFalse(app.buttons["suggest-What should I do now?"].exists)
        composer.typeText("What should I do now?\n")
        XCTAssertTrue(app.staticTexts["Care guidance is currently unavailable."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Review suggestion"].exists)
        XCTAssertFalse(app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."].exists)

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()
        verifyAvailability(in: app)
        app.tabBars.buttons["Track"].tap()
        XCTAssertTrue(app.staticTexts["Care guidance is currently unavailable."].exists)
    }

    @MainActor
    func testExplicitReminderSurvivesRelaunchWhileGuidanceIsUnavailable() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["More actions"].tap()
        XCTAssertFalse(app.buttons["Suggest a reminder"].exists)
        app.buttons["Schedule check-in"].tap()
        let name = app.textFields["Check-in name"]
        name.tap()
        name.typeText("Caregiver-set check-in")
        // The first outside tap dismisses the keyboard.
        app.buttons["Confirm check-in"].tap()
        let tab = app.tabBars.buttons["Timeline"]
        if !tab.isSelected { app.buttons["Confirm check-in"].tap() }
        XCTAssertTrue(tab.isSelected)

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()
        app.tabBars.buttons["Timeline"].tap()
        let reminder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "timelineReminder-")).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 8))
        XCTAssertTrue(reminder.label.contains("Caregiver-set check-in"))
    }

    @MainActor private func verifyAvailability(in app: XCUIApplication) {
        app.tabBars.buttons["Guide"].tap()
        XCTAssertTrue(app.staticTexts["guideGuidanceAvailability"].exists)
        XCTAssertTrue(app.buttons["See what happened last"].exists)
        XCTAssertFalse(app.staticTexts["Check the sleep space"].exists)
        XCTAssertFalse(app.staticTexts["Notice feeding cues"].exists)
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["settingsGuidanceAvailability"].exists)
        XCTAssertFalse(app.switches["Care guidance"].exists)
        app.tabBars.buttons["Timeline"].tap()
        app.buttons["careCategory"].tap()
        XCTAssertFalse(app.buttons["Suggestions"].exists)
        app.buttons["All events"].tap()
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Pack my changing bag")).firstMatch.exists)
    }
}
