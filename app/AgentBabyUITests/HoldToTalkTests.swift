import XCTest

final class HoldToTalkTests: XCTestCase {
    @MainActor
    func testDefaultModeAndKeyboardTogglePreserveDraft() {
        let app = launch()
        let hold = app.buttons["holdToTalk"]
        let mode = app.buttons["composerMode"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["homeNote"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        let idleComposer = mode.frame

        let field = app.typedComposer()
        field.typeText("A quiet draft")
        mode.tap()
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(mode.frame.minY, idleComposer.minY, accuracy: 1)

        let draft = app.typedComposer()
        XCTAssertEqual(draft.value as? String, "A quiet draft")
    }

    @MainActor
    func testReleaseSendsOneFinalTranscriptAndSlideAwayCancels() {
        let app = launch("-testHeldComposerSpeech")
        let hold = app.buttons["holdToTalk"]
        let message = app.staticTexts["Spoken test message"]
        let outside = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1))
        hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7, thenDragTo: outside)
        XCTAssertFalse(message.exists)
        XCTAssertFalse(app.staticTexts["Draft speech"].exists)

        hold.press(forDuration: 0.7)
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Spoken test message").count, 1)
        XCTAssertFalse(app.staticTexts["Draft speech"].exists)
    }

    @MainActor
    func testSilentReleaseAndUnavailableSpeechFallback() {
        let silent = launch("-testHeldComposerSilence")
        let hold = silent.buttons["holdToTalk"]
        hold.press(forDuration: 0.7)
        XCTAssertFalse(silent.staticTexts["Spoken test message"].exists)
        XCTAssertTrue(hold.isHittable)
        silent.terminate()

        let unavailable = launch()
        unavailable.buttons["holdToTalk"].press(forDuration: 0.7)
        XCTAssertTrue(unavailable.textFields["homeNote"].waitForExistence(timeout: 5))
        XCTAssertTrue(unavailable.staticTexts["On-device speech is unavailable. You can type your care note."].exists)
    }

    @MainActor
    func testImmediateSpeechFailureKeepsHoldToTalkAvailable() {
        let app = launch("-testHeldComposerInterrupt")
        let hold = app.buttons["holdToTalk"]
        hold.press(forDuration: 0.7)
        XCTAssertTrue(app.staticTexts["No speech was captured. Hold to try again, or type your care note."]
            .waitForExistence(timeout: 5))
        XCTAssertTrue(hold.isHittable)
        XCTAssertFalse(app.textFields["homeNote"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertTrue(app.typedComposer().exists)
    }

    @MainActor
    private func launch(_ extraArgument: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        if let extraArgument { app.launchArguments.append(extraArgument) }
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        return app
    }
}

extension XCUIApplication {
    @MainActor
    func typedComposer() -> XCUIElement {
        let field = textFields["homeNote"]
        if !field.exists { buttons["composerMode"].tap() }
        return field
    }
}
