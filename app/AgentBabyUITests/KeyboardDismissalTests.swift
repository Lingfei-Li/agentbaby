import XCTest

final class KeyboardDismissalTests: XCTestCase {
    @MainActor
    func testTapOutsideDismissesComposerKeyboardAndKeepsDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        let composer = app.textFields["homeNote"]
        let keyboard = app.keyboards.firstMatch
        composer.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        composer.typeText("Unsent draft")
        app.staticTexts["agentbaby"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertEqual(composer.value as? String, "Unsent draft")

        composer.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        app.buttons["More actions"].tap()
        XCTAssertTrue(app.buttons["Manual entry"].waitForExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testTapOutsideDismissesSheetAndNavigatedFormKeyboards() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        let search = app.textFields["Search activities"]
        let keyboard = app.keyboards.firstMatch
        search.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        search.typeText("nurs")
        app.navigationBars["Manual entry"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "nurs")
        app.buttons["Close"].tap()

        app.tabBars.buttons["Settings"].tap()
        app.buttons["Account"].tap()
        let username = app.textFields["Username"]
        let password = app.secureTextFields["Password"]
        username.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        username.typeText("caregiver")
        password.tap()
        password.typeText("sample-password")
        XCTAssertTrue(keyboard.exists)
        XCTAssertTrue(app.buttons["Sign in"].isEnabled)
        app.buttons["Create an account"].tap()
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertEqual(username.value as? String, "caregiver")
    }
}
