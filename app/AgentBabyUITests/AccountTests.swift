import XCTest

final class AccountTests: XCTestCase {
    @MainActor
    func testAccountEntryAndSignUpForm() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Chat"].isSelected)
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Account"].tap()
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        XCTAssertFalse(app.buttons["Sign in"].isEnabled)
        let expectsAppleSignIn = ProcessInfo.processInfo.environment["AGENTBABY_EXPECT_APPLE_SIGN_IN"] == "YES"
        XCTAssertEqual(app.buttons["Sign in with Apple"].exists, expectsAppleSignIn)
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

    @MainActor
    func testGoogleSignInCanBeCancelled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Account"].tap()

        let google = app.buttons["Continue with Google"]
        XCTAssertTrue(google.isEnabled)
        google.tap()

        let consent = app.alerts.buttons["Continue"]
        if consent.waitForExistence(timeout: 2) { consent.tap() }
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close", "Done"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 30))
        cancel.tap()

        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: google)
        wait(for: [ready], timeout: 10)
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        XCTAssertFalse(app.staticTexts["Signed in"].exists)
        XCTAssertFalse(app.staticTexts["Google sign-in couldn’t finish. Try again or sign in with your password."].exists)
    }

}
