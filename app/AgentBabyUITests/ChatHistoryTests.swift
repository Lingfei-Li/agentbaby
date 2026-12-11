import XCTest

final class ChatHistoryTests: XCTestCase {
    @MainActor func testTrackOpensAtLatestAndLoadsOlderPages() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testChatHistory", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.terminate()
        app.launchArguments.removeAll { $0 == "-testChatHistory" }
        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()

        let conversation = app.scrollViews["trackConversation"]
        let latest = app.staticTexts["Saved conversation message 60"]
        let oldest = app.staticTexts["Saved conversation message 1"]
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        XCTAssertTrue(latest.isHittable)
        XCTAssertFalse(oldest.exists)
        let latestView = XCTAttachment(screenshot: app.screenshot())
        latestView.name = "Track opens at latest message"
        latestView.lifetime = .keepAlways
        add(latestView)

        let middle = conversation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        let lower = conversation.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let loadOlder = conversation.buttons["Load older messages"]
        let identity = app.descendants(matching: .any)["pipIdentity"].firstMatch
        let prompts = app.descendants(matching: .any)["trackPromptCarousel"].firstMatch
        let profile = app.descendants(matching: .any)["profilePromptCard"].firstMatch
        let headerBottom = [identity, prompts, profile].filter { $0.exists }.map { $0.frame.maxY }.max() ?? 0
        for _ in 0..<15 {
            if oldest.exists && oldest.isHittable && oldest.frame.midY > headerBottom { break }
            if loadOlder.exists && loadOlder.isHittable && loadOlder.frame.midY > headerBottom {
                loadOlder.tap()
            } else {
                middle.press(forDuration: 0.05, thenDragTo: lower, withVelocity: .fast, thenHoldForDuration: 0)
            }
        }
        XCTAssertTrue(oldest.isHittable)

        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("A new chat message\n")
        let sent = app.staticTexts["A new chat message"]
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        XCTAssertTrue(sent.isHittable)
    }
}
