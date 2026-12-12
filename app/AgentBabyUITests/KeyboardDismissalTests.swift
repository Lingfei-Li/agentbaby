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
        let more = app.buttons["More actions"]
        let manual = app.buttons["Manual entry"]
        more.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertFalse(manual.exists)
        more.tap()
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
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
        let close = app.buttons["Close"]
        close.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "nurs")
        close.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))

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
        let create = app.buttons["Create an account"]
        let email = app.textFields["Email"]
        create.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertFalse(email.exists)
        create.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertEqual(username.value as? String, "caregiver")
    }
}

extension XCUIElement {
    @MainActor
    func tapAfterDismissingKeyboard(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), file: file, line: line)
        }
        tap()
    }
}
