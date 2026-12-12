import XCTest

final class PipToolAgentTests: XCTestCase {
    @MainActor
    func testChatReminderSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testPipToolAgent"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()

        let composer = app.textFields["homeNote"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Please remind me in 15 minutes to wash the bottle.\n")
        let receipt = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Reminder saved in Timeline.")).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 60))
        XCTAssertTrue(receipt.label.contains("wash the bottle"))

        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "0"
        app.launch()
        app.tabBars.buttons["Timeline"].tap()
        let reminder = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "wash the bottle")).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
    }

    @MainActor
    func testChatUsesLocalHelpDocument() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testPipToolAgent"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()

        let composer = app.textFields["homeNote"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("How do I log a diaper here?\n")
        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Timeline shows the care entries you save.")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 60))
        XCTAssertFalse(answer.label.contains("Couldn’t complete"))
    }
}
