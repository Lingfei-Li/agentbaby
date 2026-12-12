import XCTest

final class ObservabilityTests: XCTestCase {
    @MainActor func testSampleResetClearsBothDetailedLogs() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("Synthetic reset marker\n")
        XCTAssertTrue(app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."]
            .waitForExistence(timeout: 8))

        let settings = app.tabBars.buttons["Settings"]
        settings.tap()
        app.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        XCTAssertTrue(app.staticTexts["Write care ledger"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        app.buttons["Traces"].tap()
        XCTAssertTrue(app.buttons["pipTraceEntry"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons["LLM"].tap()
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["Reset to sample data"].tap()
        app.alerts.buttons["Replace care data"].tap()
        XCTAssertTrue(app.staticTexts["Sample data restored."].exists)
        app.buttons["Developer Log"].tap()
        XCTAssertTrue(app.staticTexts["No log entries yet"].exists)
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        app.buttons["Traces"].tap()
        XCTAssertTrue(app.staticTexts["No traces yet"].exists)
    }

    @MainActor func testCorrelatedSyntheticTurns() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testObservabilityModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let composer = app.textFields["homeNote"]
        for (index, message) in ["Log a wet diaper", "I had another wet diaper", "Wet diaper just now"].enumerated() {
            composer.tap()
            composer.typeText(message + "\n")
            let receipts = app.staticTexts.matching(identifier: "Entry saved.")
            let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", index + 1), object: receipts)
            XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 12), .completed)
        }
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["careRecord-diaper"].exists)
    }

    @MainActor func testLocalTrackingReplayKeepsValidationBeforeCommit() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let original = "Who are you?"
        let revised = "How do I log care?"
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText(original + "\n")
        XCTAssertTrue(app.staticTexts["I’m Pip. I help you track my care."].waitForExistence(timeout: 8))
        app.staticTexts[original].press(forDuration: 1)
        app.buttons["Edit"].tap()
        let field = app.descendants(matching: .any)["revisedMessage"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count) + revised)
        app.navigationBars["Edit message"].staticTexts["Edit message"].tap()
        app.buttons["Save edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit message"].waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[revised].exists)
        XCTAssertTrue(app.staticTexts["Type what happened, or tap + and choose Manual entry."].exists)
        XCTAssertTrue(app.staticTexts["Edited"].exists)
    }

    @MainActor func testSyntheticCaptureBridge() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let start = app.buttons["Start multimodal mode"]
        start.tap()
        XCTAssertTrue(app.staticTexts["Camera access is off"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Allow SimulatorCapture"))
            .firstMatch.waitForExistence(timeout: 8))
        app.buttons["Exit multimodal mode"].tap()
        start.tap()

        let live = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["Live camera", "Possible bottle"])).firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Simulator capture disconnected. Restart the Mac bridge."].waitForExistence(timeout: 8))
    }

    @MainActor func testReleasePrivacy() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["Chat"].tap()
        let composer = app.textFields["homeNote"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("When was my last bottle? OBS_PRIVATE_PROMPT_SENTINEL\n")
        XCTAssertTrue(app.staticTexts["When was my last bottle? OBS_PRIVATE_PROMPT_SENTINEL"].waitForExistence(timeout: 8))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["Developer"].exists)
        XCTAssertFalse(app.buttons["Developer Log"].exists)
        XCTAssertFalse(app.buttons["Traces"].exists)
    }
}
