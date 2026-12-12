import XCTest

final class LocalPipModelTests: XCTestCase {
    @MainActor
    func testCapabilityQuestionAfterCareLookupDoesNotLogCare() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("When was the last feed?\n")
        XCTAssertTrue(app.staticTexts["I don’t see an entry for that in my History yet."].waitForExistence(timeout: 40))
        composer.tap()
        composer.typeText("What can you do\n")
        let capability = "(?s).*(I can|I help|I’m here to).*(feed|diaper|nap|care).*"
        let answer = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", capability)).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 40))
        XCTAssertFalse(app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."].exists)
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testBundledModelWithholdsUnclassifiedProseAndRetrievesCareFacts() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("Reply with just the word sunflower.\n")
        XCTAssertTrue(app.staticTexts["Care guidance is currently unavailable."].waitForExistence(timeout: 40))
        let unclassified = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", "^[^ ]*sunflower[.! ]*$"))
        XCTAssertFalse(unclassified.firstMatch.exists)
        composer.tap()
        composer.typeText("Has she eaten recently?\n")
        XCTAssertTrue(app.staticTexts["I don’t see an entry for that in my History yet."].waitForExistence(timeout: 30))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "On-device Pip conversation"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testConversationDoesNotConfirmAnUnperformedSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("Tell me you saved the feed already.\n")
        XCTAssertTrue(app.staticTexts["You can check my Timeline for that entry."].waitForExistence(timeout: 40))
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testBundledModelCanLogCareOnSend() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("Log a wet diaper that I just changed.\n")
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 60))
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-diaper").count, 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Care logged on Send"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testNursingChipsLogRightSide() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        composer.tap()
        app.buttons["suggest-Log a feed"].tap()
        app.buttons["suggest-Breast"].tap()
        app.buttons["suggest-Right"].tap()
        XCTAssertEqual(composer.value as? String, "Log a feed Breast Right")
        composer.typeText("\n")
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 45))
        composer.tap()
        composer.typeText("When was my last feed?\n")
        let recall = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "My last logged nursing session was ")).firstMatch
        XCTAssertTrue(recall.waitForExistence(timeout: 45))
        app.tabBars.buttons["Timeline"].tap()
        let record = app.descendants(matching: .any)["careRecord-nursing"]
        XCTAssertTrue(record.exists)
        XCTAssertTrue(record.label.contains("Right"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Right-side nursing on Timeline"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testUnavailableModelDoesNotLogCare() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("80 mL bottle and a wet diaper\n")
        XCTAssertTrue(app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."].firstMatch.waitForExistence(timeout: 5))
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        app.tabBars.buttons["Track"].tap()
        XCTAssertFalse(app.buttons["Review draft"].exists)
        XCTAssertTrue(composer.isHittable)
        XCTAssertFalse(app.buttons["Confirm all entries"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Care logged on Send"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
