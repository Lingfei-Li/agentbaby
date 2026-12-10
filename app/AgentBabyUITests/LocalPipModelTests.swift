import XCTest

final class LocalPipModelTests: XCTestCase {
    @MainActor
    func testBundledModelRepliesAndRetrievesCareFacts() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("Reply with just the word sunflower.\n")
        let answer = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", "^[^ ]*sunflower[.! ]*$")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 40), "Expected a generated reply to the supplied word.")
        composer.tap()
        composer.typeText("Has she eaten recently?\n")
        XCTAssertTrue(app.staticTexts["There’s no matching entry in History yet."].waitForExistence(timeout: 30))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "On-device Pip conversation"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testUnavailableModelKeepsDraftAndComposer() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("80 mL bottle and a wet diaper\n")
        XCTAssertTrue(app.buttons["Review draft"].waitForExistence(timeout: 4))
        XCTAssertTrue(composer.isHittable)
        XCTAssertFalse(app.buttons["Confirm all entries"].exists)
    }
}
