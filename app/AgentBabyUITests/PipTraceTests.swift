import XCTest

final class PipTraceTests: XCTestCase {
    @MainActor
    func testTraceContainsRequestModelStagesAndVisibleReply() {
        let app = launch()
        send("What can you do", in: app)
        let capability = "(?s).*(I can|I help|I’m here to).*(feed|diaper|nap|care).*"
        let answer = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", capability)).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 40))

        openTraceList(in: app)
        app.buttons["pipTraceEntry"].firstMatch.tap()
        let trace = app.staticTexts["pipTracePayload"].label
        for field in ["What can you do", "Route", "Reply wording", "systemPrompt", "promptTokens", "visibleReply", "Completed"] {
            XCTAssertTrue(trace.contains(field), "Trace is missing \(field)")
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "LLM Trace detail"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        app.navigationBars.buttons["Traces"].tap()
        app.buttons["Clear traces"].tap()
        XCTAssertTrue(app.staticTexts["No traces yet"].exists)
    }

    @MainActor
    func testFailedProviderRetainsInputAndError() {
        let app = launch(providerUnavailable: true)
        send("A 60 mL bottle", in: app)
        XCTAssertTrue(app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."].waitForExistence(timeout: 8))

        openTraceList(in: app)
        app.buttons["pipTraceEntry"].firstMatch.tap()
        let trace = app.staticTexts["pipTracePayload"].label
        for field in ["A 60 mL bottle", "UnavailablePipModel", "error", "Failed", "I couldn’t complete"] {
            XCTAssertTrue(trace.contains(field), "Trace is missing \(field)")
        }
    }

    @MainActor private func launch(providerUnavailable: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        if providerUnavailable { app.launchArguments.append("-testUnavailableModel") }
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        continueAfterFailure = false
        app.launch()
        return app
    }

    @MainActor private func send(_ text: String, in app: XCUIApplication) {
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText(text + "\n")
    }

    @MainActor private func openTraceList(in app: XCUIApplication) {
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        app.buttons["Traces"].tap()
        XCTAssertTrue(app.buttons["pipTraceEntry"].firstMatch.waitForExistence(timeout: 5))
    }
}
