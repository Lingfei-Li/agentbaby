import XCTest

final class SampleResetTests: XCTestCase {
    @MainActor func testResetCancelConfirmAndRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        app.buttons["Confirm entry"].tap()
        let tabs = app.tabBars.buttons
        tabs["Settings"].tap()
        let reset = app.buttons["Reset to sample data"]
        XCTAssertFalse(reset.exists)
        app.buttons["Developer"].tap()
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        app.alerts.buttons["Cancel"].tap()
        tabs["Timeline"].tap()
        XCTAssertTrue(app.buttons["careRecord-bottle"].exists)
        XCTAssertFalse(app.staticTexts["Sample calendar"].exists)
        tabs["Settings"].tap()
        reset.tap()
        app.alerts.buttons["Replace care data"].tap()
        XCTAssertTrue(app.staticTexts["Sample data restored."].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        tabs["Timeline"].tap()
        XCTAssertFalse(app.staticTexts["Sample calendar"].exists)
        tabs["Guide"].tap()
        app.buttons["See what happened last"].tap()
        let bottles = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
        XCTAssertTrue(bottles.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor func testEditedMessageReplacesItsOwnBottle() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let field = app.textFields["homeNote"]
        field.tap()
        field.typeText("Bottle 70 mL\n")
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 55))
        let sent = app.staticTexts["Bottle 70 mL"]
        sent.press(forDuration: 1)
        app.buttons["Edit"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(sent.exists)
        sent.press(forDuration: 1)
        app.buttons["Edit"].tap()
        let revise = app.descendants(matching: .any)["revisedMessage"].firstMatch
        revise.tap()
        revise.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Bottle 70 mL".count) + "Bottle 80 mL")
        app.buttons["Save edit"].tapAfterDismissingKeyboard(in: app)
        XCTAssertTrue(app.staticTexts["Edited"].waitForExistence(timeout: 55))
        app.tabBars.buttons["Guide"].tap()
        app.buttons["See what happened last"].tap()
        let bottles = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
        XCTAssertEqual(bottles.count, 1)
        XCTAssertTrue(bottles.firstMatch.label.contains("80 mL"))
    }

    @MainActor func testSharedComposerKeepsDraftAndSendsToTrack() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.tabBars.buttons["Timeline"].tap()
        let field = app.textFields["homeNote"]
        field.tap()
        field.typeText("Hello Pip")
        app.tabBars.buttons["Guide"].tapAfterDismissingKeyboard(in: app)
        XCTAssertEqual(field.value as? String, "Hello Pip")
        field.tap()
        field.typeText("\n")
        XCTAssertTrue(app.tabBars.buttons["Chat"].isSelected)
        XCTAssertTrue(app.staticTexts["Hello Pip"].exists)
    }
}
