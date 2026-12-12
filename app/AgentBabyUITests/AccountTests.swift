import XCTest

final class AccountTests: XCTestCase {
    @MainActor
    func testAccountEntryAndSignUpForm() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Track"].isSelected)
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Account"].tap()
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        XCTAssertFalse(app.buttons["Sign in"].isEnabled)
        app.buttons["Create an account"].tap()
        XCTAssertTrue(app.textFields["Email"].exists)
        XCTAssertFalse(app.buttons["Sign up"].isEnabled)
        let username = app.textFields["Username"]
        username.tap()
        username.typeText("signup-test")
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("signup-test@example.invalid")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("A")
        let strongPassword = app.buttons["Fill Strong Password"]
        if strongPassword.waitForExistence(timeout: 2) {
            let dismiss = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Dismiss"])).firstMatch
            dismiss.tap()
            XCTAssertTrue(strongPassword.waitForNonExistence(timeout: 5))
        }
        password.tap()
        password.typeText("a1!x")
        XCTAssertFalse(app.buttons["Sign up"].isEnabled)
        password.typeText("yz9A")
        XCTAssertTrue(app.buttons["Sign up"].isEnabled)
        app.navigationBars["Account"].staticTexts["Account"].tap()
        app.buttons["Back to sign in"].tap()
        XCTAssertFalse(app.textFields["Email"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Account sign in"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
