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
        let copyAll = app.buttons["developerCopyAll"]
        copyAll.tap()
        XCTAssertEqual(copyAll.label, "Copied")
        app.buttons["developerCopyPayloadSections"].tap()
        app.buttons["Copy request"].tap()

        app.navigationBars.buttons["Traces"].tap()
        app.navigationBars.buttons["LLM"].tap()
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        let level = app.descendants(matching: .any)["developerLogLevel"].firstMatch
        level.tap()
        app.buttons["Error"].tap()
        let category = app.descendants(matching: .any)["developerLogCategory"].firstMatch
        category.tap()
        app.buttons["API"].tap()
        XCTAssertFalse(app.staticTexts["Chat · Failed"].exists)
        category.tap()
        app.buttons["LLM"].tap()
        XCTAssertTrue(app.staticTexts["Chat · Failed"].exists)
        app.buttons["Clear"].tap()
        XCTAssertTrue(app.staticTexts["No log entries yet"].exists)
    }

    @MainActor
    func testDeveloperLogFilterCombinationsAndCareReset() {
        let app = launch(providerUnavailable: true)
        send("Synthetic handoff filter check", in: app)
        let failure = app.staticTexts["I couldn’t complete that request. Try again or use Manual entry."]
        XCTAssertTrue(failure.waitForExistence(timeout: 8))
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()

        let level = app.descendants(matching: .any)["developerLogLevel"].firstMatch
        let category = app.descendants(matching: .any)["developerLogCategory"].firstMatch
        let failedTurn = app.staticTexts["Chat · Failed"]
        XCTAssertTrue(failedTurn.exists)

        level.tap()
        app.buttons["Info"].tap()
        XCTAssertFalse(failedTurn.exists)
        XCTAssertTrue(app.staticTexts["Write care ledger"].firstMatch.exists)
        category.tap()
        app.buttons["LLM"].tap()
        XCTAssertTrue(app.staticTexts["No matching entries"].exists)
        capture("Developer Log - Info and LLM empty state", in: app)
        level.tap()
        app.buttons["Error"].tap()
        XCTAssertTrue(failedTurn.exists)
        capture("Developer Log - Error and LLM", in: app)
        failedTurn.tap()
        let details = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Synthetic handoff filter check")).firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.label.contains("UnavailablePipModel"))
        XCTAssertTrue(details.label.contains("Failed"))
        app.navigationBars.buttons["Developer Log"].tap()
        level.tap()
        app.buttons["All levels"].tap()
        XCTAssertTrue(failedTurn.exists)
        category.tap()
        app.buttons["Storage"].tap()
        XCTAssertTrue(app.staticTexts["No matching entries"].exists)
        category.tap()
        app.buttons["All categories"].tap()
        XCTAssertTrue(failedTurn.exists)
        XCTAssertTrue(app.staticTexts["Write care ledger"].firstMatch.exists)
        app.buttons["Clear"].tap()
        XCTAssertTrue(app.staticTexts["No log entries yet"].exists)

        app.navigationBars.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        app.buttons["Traces"].tap()
        XCTAssertTrue(app.staticTexts["No traces yet"].exists)
        app.navigationBars.buttons["LLM"].tap()
        app.navigationBars.buttons["Developer"].tap()
        app.navigationBars.buttons["Settings"].tap()

        app.tabBars.buttons["Chat"].tap()
        send("Synthetic reset check", in: app)
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        XCTAssertTrue(failedTurn.waitForExistence(timeout: 8))
        app.navigationBars.buttons["Developer"].tap()
        app.navigationBars.buttons["Settings"].tap()
        app.buttons["Reset to sample data"].tap()
        app.alerts.buttons["Replace care data"].tap()
        XCTAssertTrue(app.staticTexts["Sample data restored."].exists)
        app.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        XCTAssertTrue(app.staticTexts["No log entries yet"].exists)
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        app.buttons["Traces"].tap()
        XCTAssertTrue(app.staticTexts["No traces yet"].exists)
    }

    @MainActor private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
