import XCTest

final class DataInspectorTests: XCTestCase {
    @MainActor func testReadsConfirmedCareAndEmptyPhotoStore() {
        let app = launchInspectorApp()
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        app.buttons["Confirm entry"].tap()
        openInspector(in: app)
        let overview = XCTAttachment(screenshot: app.screenshot())
        overview.name = "Data Inspector stores"
        overview.lifetime = .keepAlways
        add(overview)

        app.buttons.containing(.staticText, identifier: "Profile photos").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No records"].exists)
        app.navigationBars.buttons["Data Inspector"].tap()
        app.buttons.containing(.staticText, identifier: "Care ledger").firstMatch.tap()
        app.buttons.containing(.staticText, identifier: "Care events").firstMatch.tap()
        app.buttons["inspectorRecord-0"].tap()
        let values = app.staticTexts["inspectorRecordData"]
        XCTAssertTrue(values.label.contains("\"kind\" : \"bottle\""))
        XCTAssertTrue(values.label.contains("\"id\""))
        XCTAssertFalse(app.buttons["Save"].exists)
        let record = XCTAttachment(screenshot: app.screenshot())
        record.name = "Data Inspector bottle record"
        record.lifetime = .keepAlways
        add(record)
    }

    @MainActor func testPagesEverySampleRecord() {
        let app = launchInspectorApp(sampleWeek: true)
        openInspector(in: app)
        app.buttons.containing(.staticText, identifier: "Care ledger").firstMatch.tap()
        let sampleWeek = app.buttons.containing(.staticText, identifier: "Sample week").firstMatch
        app.swipeUp()
        sampleWeek.tap()
        let page = app.staticTexts["inspectorPageNumber"]
        XCTAssertEqual(page.label, "Page 1 of 4")
        XCTAssertFalse(app.buttons["Previous"].isEnabled)
        app.buttons["inspectorRecord-0"].tap()
        let newestPayload = app.staticTexts["inspectorRecordData"].label
        let newestDate = newestPayload.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}"#, options: .regularExpression)
        let newest = newestDate.map { String(newestPayload[$0]) }
        app.navigationBars.buttons["Sample week"].tap()
        for number in 2...4 {
            app.buttons["Next"].tap()
            XCTAssertEqual(page.label, "Page \(number) of 4")
            XCTAssertTrue(app.buttons["inspectorRecord-\((number - 1) * 20)"].exists)
        }
        XCTAssertFalse(app.buttons["Next"].isEnabled)
        for _ in 0..<8 where !app.buttons["inspectorRecord-79"].isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["inspectorRecord-79"].isHittable)
        app.buttons["inspectorRecord-79"].tap()
        let oldest = app.staticTexts["inspectorRecordData"].label
        XCTAssertTrue(oldest.contains("\"isSample\" : true"))
        let oldestDate = oldest.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}"#, options: .regularExpression)
        XCTAssertNotNil(newest)
        XCTAssertNotNil(oldestDate)
        if let newest, let oldestDate { XCTAssertGreaterThan(newest, String(oldest[oldestDate])) }
    }

    @MainActor func testReadsStoredPreference() {
        let app = launchInspectorApp()
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Proactive suggestions"]
        let original = toggle.value as? String
        XCTAssertNotNil(original)
        toggle.tap()
        let expected = toggle.value as? String == "1" ? "true" : "false"

        openInspector(in: app)
        app.buttons.containing(.staticText, identifier: "App preferences").firstMatch.tap()
        app.buttons.containing(.staticText, identifier: "Proactive suggestions").firstMatch.tap()
        XCTAssertEqual(app.staticTexts["inspectorRecordData"].label, expected)

        app.navigationBars.buttons["App preferences"].tap()
        app.navigationBars.buttons["Data Inspector"].tap()
        app.navigationBars.buttons["Debug"].tap()
        app.navigationBars.buttons["Settings"].tap()
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, original)
    }

    @MainActor private func launchInspectorApp(sampleWeek: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        if sampleWeek { app.launchEnvironment["USE_SAMPLE_WEEK"] = "1" }
        app.launch()
        return app
    }

    @MainActor private func openInspector(in app: XCUIApplication) {
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Debug"].tap()
        app.buttons["Data Inspector"].tap()
        XCTAssertTrue(app.navigationBars["Data Inspector"].exists)
    }
}
