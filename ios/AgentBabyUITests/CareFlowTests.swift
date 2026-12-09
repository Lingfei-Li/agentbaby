import XCTest

final class CareFlowTests: XCTestCase {
    @MainActor
    func testBatchCorrectionConfirmationAndUndo() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["Type"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "careNote").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("70 mL bottle and a wet diaper")
        app.buttons["Review entries"].tap()

        let correct = app.buttons["Correct bottle amount"]
        XCTAssertTrue(correct.waitForExistence(timeout: 5))
        correct.tap()
        let correction = app.textFields["Amount correction"]
        XCTAssertTrue(correction.waitForExistence(timeout: 5))
        correction.tap()
        correction.typeText("Actually, 80 mL")
        app.buttons["Apply correction"].tap()
        XCTAssertTrue(app.staticTexts["Entry 1 of 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Amount"].value as? String, "80")
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Diaper"].exists)

        app.buttons["Close"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)

        app.tabBars.buttons["Today"].tap()
        app.buttons["Resume review"].tap()
        app.buttons["Confirm all entries"].tap()
        XCTAssertTrue(app.staticTexts["2 entries saved."].waitForExistence(timeout: 5))
        app.tabBars.buttons["History"].tap()
        let bottle = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
        let diaper = app.descendants(matching: .any).matching(identifier: "careRecord-diaper")
        XCTAssertEqual(bottle.count, 1)
        XCTAssertEqual(diaper.count, 1)
        XCTAssertTrue(bottle.firstMatch.label.contains("80 mL"))
        XCTAssertTrue(diaper.firstMatch.label.contains("Wet"))
        app.buttons["Undo last log"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testCameraFallbackKeepsLoggingAvailable() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["Open camera"].tap()
        XCTAssertTrue(app.staticTexts["Camera is unavailable here. You can type or enter the details manually."].waitForExistence(timeout: 5))
        app.buttons["Manual entry"].firstMatch.tap()
        let diaper = app.buttons["Diaper"]
        XCTAssertTrue(diaper.waitForExistence(timeout: 5))
        diaper.tap()
        XCTAssertTrue(app.buttons["Confirm entry"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testNapTimerSurvivesRelaunchAndFinishesOnce() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["Start nap timer"].tap()
        XCTAssertTrue(app.staticTexts["Nap timer running"].exists)
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["Finish nap"].waitForExistence(timeout: 5))
        app.buttons["Finish nap"].tap()
        app.buttons["Confirm entry"].tap()
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Finish nap"].exists)
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-nap").count, 1)
    }
}
