import XCTest

final class DevPipScreenTests: XCTestCase {

    @MainActor
    func testManualAPIFormsShowJSONForSuccessAndError() throws {
        continueAfterFailure = false
        let app = launchAPITester()
        let send = app.buttons["Send request"]
        let status = app.staticTexts["apiTestingStatus"]
        let body = app.staticTexts["apiTestingResponse"]
        send.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        XCTAssertEqual(status.label, "HTTP 200")
        XCTAssertTrue(body.label.contains(#""status" : "ok""#))
        XCTAssertTrue(app.staticTexts["apiTestingDuration"].exists)
        let request = app.staticTexts["apiTestingRequest"]
        for _ in 0..<3 where !request.isHittable { app.swipeUp() }
        XCTAssertTrue(request.label.hasPrefix("GET https://"))
        XCTAssertTrue(request.label.hasSuffix("/health"))
        XCTAssertEqual(app.staticTexts["apiTestingRequestBody"].label, "No request body")
        for _ in 0..<3 where !app.buttons["apiTestingEndpoint"].isHittable { app.swipeDown() }

        app.buttons["apiTestingEndpoint"].tap()
        app.buttons["Content manifest"].tap()
        let region = app.textFields["apiTesting-region"]
        XCTAssertEqual(region.value as? String, "US")
        XCTAssertEqual(app.textFields["apiTesting-locale"].value as? String, "en-US")
        region.tap()
        region.typeText("G\n")
        XCTAssertEqual((region.value as? String)?.count, 3)
        send.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let failureStatus = try XCTUnwrap(Int(status.label.dropFirst("HTTP ".count)))
        XCTAssertTrue((400...599).contains(failureStatus))
        let failureJSON = try JSONSerialization.jsonObject(with: Data(body.label.utf8)) as? [String: Any]
        XCTAssertNotNil(failureJSON?["error"] ?? failureJSON?["message"])
        let copyAll = app.buttons["developerCopyAll"]
        copyAll.tap()
        XCTAssertEqual(copyAll.label, "Copied")
        let copyResponse = app.buttons["developerCopyAPIResponse"]
        for _ in 0..<3 where !copyResponse.isHittable { app.swipeUp() }
        copyResponse.tap()
        XCTAssertEqual(copyResponse.label, "Copied")

        app.navigationBars.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        app.buttons.containing(.staticText, identifier: "GET /v1/content/manifest").firstMatch.tap()
        let details = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Total response time:")).firstMatch
        XCTAssertTrue(details.exists)
        XCTAssertTrue(details.label.contains("Request: GET https://"))
        XCTAssertTrue(details.label.contains("Response: HTTP \(failureStatus)"))
        app.buttons["developerCopyPayloadSections"].tap()
        app.buttons["Copy Response"].tap()
    }

    @MainActor
    func testPipTurnFormClearsTabBarAndRestoresSettingsComposer() {
        continueAfterFailure = false
        let app = launchAPITester()
        app.buttons["apiTestingEndpoint"].tap()
        app.buttons["Pip turn"].tap()
        XCTAssertTrue(app.textFields["apiTesting-turnId"].exists)
        let input = app.descendants(matching: .any)["apiTesting-input"].firstMatch
        XCTAssertEqual(input.value as? String, "Explain how a prism separates white light.")
        XCTAssertTrue(app.staticTexts["Optional"].exists)
        XCTAssertTrue(app.staticTexts["Server default"].exists)
        let send = app.buttons["Send request"]
        XCTAssertTrue(send.exists)
        XCTAssertFalse(app.textFields["homeNote"].exists)
        for _ in 0..<3 where send.frame.maxY > app.tabBars.firstMatch.frame.minY {
            app.swipeUp()
        }
        XCTAssertLessThanOrEqual(send.frame.maxY, app.tabBars.firstMatch.frame.minY)

        app.navigationBars.buttons["Developer"].tap()
        XCTAssertFalse(app.textFields["homeNote"].exists)
        app.navigationBars.buttons["Settings"].tap()
        XCTAssertTrue(app.textFields["homeNote"].exists)
        app.buttons["Account"].tap()
        XCTAssertTrue(app.textFields["homeNote"].exists)
    }

    @MainActor
    private func launchAPITester() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["AGENTBABY_DEV_ACCESS_TOKEN"] = ""
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["API Testing"].tap()
        return app
    }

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
