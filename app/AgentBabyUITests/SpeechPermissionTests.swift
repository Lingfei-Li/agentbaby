import XCTest

final class SpeechPermissionTests: XCTestCase {
    @MainActor
    func testWelcomeCanGrantVoicePermissions() {
        let app = launch("-testSpeechWelcome")
        XCTAssertTrue(app.staticTexts["Welcome to agentbaby"].exists)
        XCTAssertTrue(app.staticTexts["Microphone"].exists)
        XCTAssertTrue(app.staticTexts["Speech Recognition"].exists)
        app.buttons["Enable voice input"].tap()
        XCTAssertTrue(app.buttons["holdToTalk"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    @MainActor
    func testSkipWelcomeOpensTypingAndCanEnableVoiceLater() {
        let app = launch("-testSpeechWelcome")
        app.buttons["Continue with typing"].tap()
        XCTAssertTrue(app.textFields["homeNote"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["composerMode"].tap()
        let alert = app.alerts["Hold to talk needs permission"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Enable voice input"].tap()
        XCTAssertTrue(app.buttons["holdToTalk"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testEitherDenialDefaultsToTypingAndExplainsHowToReenable() {
        for denied in ["-testMicrophoneDenied", "-testSpeechDenied"] {
            let app = launch(denied)
            let field = app.textFields["homeNote"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["holdToTalk"].exists)
            field.tap()
            field.typeText("Unsent draft")
            app.buttons["composerMode"].tap()
            let alert = app.alerts["Hold to talk needs permission"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            XCTAssertTrue(alert.buttons["Open Settings"].exists)
            XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Speech Recognition")).firstMatch.exists)
            alert.buttons["Keep typing"].tap()
            XCTAssertEqual(field.value as? String, "Unsent draft")
            app.terminate()
        }
    }

    @MainActor
    private func launch(_ fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", fixture]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        return app
    }
}
