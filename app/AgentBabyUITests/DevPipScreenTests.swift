import XCTest

final class DevPipScreenTests: XCTestCase {
    @MainActor
    func testSyntheticSampleRequiresDevToken() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["AGENTBABY_DEV_ACCESS_TOKEN"] = ""
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Dev API"].tap()
        XCTAssertTrue(app.staticTexts["Explain how a prism separates white light."].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Check dev gateway"].isEnabled)
        XCTAssertTrue(app.buttons["Verify synthetic content bundle"].isEnabled)
        XCTAssertFalse(app.buttons["Start new sample"].isEnabled)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Synthetic Pip dev API"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
