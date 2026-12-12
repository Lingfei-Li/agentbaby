import XCTest

final class DataInspectorTests: XCTestCase {
    @MainActor func testListsLedgerFileAndReadsConfirmedCare() {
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

        openFileStorage(in: app)
        XCTAssertTrue(app.staticTexts["records.sqlite"].exists)
        XCTAssertFalse(app.buttons["inspectorPhotoArchive"].exists)
        XCTAssertFalse(app.staticTexts["simulator-capture.json"].exists)
        app.navigationBars.buttons["Data Inspector"].tap()
        app.buttons.containing(.staticText, identifier: "Database").firstMatch.tap()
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

    @MainActor func testFileInventoryShowsBundledFilesAndStoredPhotos() {
        let app = launchInspectorApp(profilePhoto: true)
        openInspector(in: app)
        openFileStorage(in: app)
        XCTAssertTrue(app.staticTexts["On this device"].exists)
        XCTAssertTrue(app.staticTexts["Pre-installed"].exists)
        let files = XCTAttachment(screenshot: app.screenshot())
        files.name = "Data Inspector file storage"
        files.lifetime = .keepAlways
        add(files)

        let archive = app.buttons["inspectorPhotoArchive"]
        XCTAssertTrue(archive.exists)
        archive.tap()
        XCTAssertTrue(app.navigationBars["Profile photos"].exists)
        app.buttons["inspectorRecord-0"].tap()
        XCTAssertTrue(app.images["Photo 1"].exists)
        app.navigationBars.buttons["Profile photos"].tap()
        app.navigationBars.buttons["File storage"].tap()

        let seed = app.staticTexts["sample-care-week.json"]
        for _ in 0..<4 where !seed.isHittable { app.swipeUp() }
        XCTAssertTrue(seed.isHittable)
        XCTAssertFalse(app.staticTexts["embedded.mobileprovision"].exists)
    }

    @MainActor func testPagesEverySampleRecord() {
        let app = launchInspectorApp()
        openInspector(in: app)
        app.buttons.containing(.staticText, identifier: "Database").firstMatch.tap()
        XCTAssertFalse(app.staticTexts["Sample week"].exists)
        app.navigationBars.buttons["Data Inspector"].tap()
        openFileStorage(in: app)
        let sample = app.buttons["inspectorBundleFile-sample-care-week.json"]
        for _ in 0..<4 where !sample.isHittable { app.swipeUp() }
        sample.tap()
        checkSamplePages(in: app, title: "Sample data")
    }

    @MainActor private func checkSamplePages(in app: XCUIApplication, title: String) {
        let page = app.staticTexts["inspectorPageNumber"]
        XCTAssertEqual(page.label, "Page 1 of 4")
        XCTAssertFalse(app.buttons["Previous"].isEnabled)
        app.buttons["inspectorRecord-0"].tap()
        let newestPayload = app.staticTexts["inspectorRecordData"].label
        let newestDate = newestPayload.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}"#, options: .regularExpression)
        let newest = newestDate.map { String(newestPayload[$0]) }
        app.navigationBars.buttons[title].tap()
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
        let toggle = app.switches["Show composer suggestions"]
        let original = toggle.value as? String
        XCTAssertNotNil(original)
        toggle.tap()
        let expected = toggle.value as? String == "1" ? "On" : "Off"

        openInspector(in: app)
        let preference = app.descendants(matching: .any)["inspectorPreference-showSuggestions"]
        XCTAssertFalse(preference.exists)
        app.buttons["App Preferences"].tap()
        XCTAssertEqual(preference.label, "Show composer suggestions")
        XCTAssertEqual(preference.value as? String, expected)
        XCTAssertFalse(app.buttons["inspectorPreference-showSuggestions"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["inspectorPreference-cameraPaused"].exists)
        let theme = app.descendants(matching: .any)["inspectorPreference-nightAppearance"]
        XCTAssertEqual(theme.label, "Theme")
        XCTAssertTrue(["Forest", "Dusk"].contains(theme.value as? String ?? ""))

        app.navigationBars.buttons["Data Inspector"].tap()
        app.navigationBars.buttons["Developer"].tap()
        app.navigationBars.buttons["Settings"].tap()
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, original)
    }

    @MainActor func testDatabaseResetReplacesCareWithSavedRecords() {
        let app = launchInspectorApp(profilePhoto: true)
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        app.buttons["Confirm entry"].tap()
        openInspector(in: app)
        app.buttons.containing(.staticText, identifier: "Database").firstMatch.tap()

        let reset = app.buttons["Reset to sample data"]
        for _ in 0..<8 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        app.alerts.buttons["Cancel"].tap()
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.buttons["careRecord-bottle"].exists)
        app.tabBars.buttons["Settings"].tap()
        reset.tap()
        app.alerts.buttons["Replace care data"].tap()
        XCTAssertTrue(app.staticTexts["Sample data restored."].waitForExistence(timeout: 5))
        let care = app.buttons.containing(.staticText, identifier: "Care events").firstMatch
        for _ in 0..<8 where !care.isHittable { app.swipeDown() }
        XCTAssertFalse(app.staticTexts["Sample week"].exists)
        for collection in ["Care events", "Conversation", "Reminders", "Handoffs"] {
            let row = app.buttons.containing(.staticText, identifier: collection).firstMatch
            row.tap()
            let record = app.buttons["inspectorRecord-0"]
            XCTAssertTrue(record.exists)
            record.tap()
            let payload = app.staticTexts["inspectorRecordData"].label
            XCTAssertFalse(payload.contains("\"isSample\""))
            if collection == "Handoffs" { XCTAssertTrue(payload.contains("\"kind\"")) }
            app.navigationBars.buttons[collection].tap()
            app.navigationBars.buttons["Database"].tap()
        }
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertFalse(app.staticTexts["Sample calendar"].exists)
        app.tabBars.buttons["Settings"].tap()
        app.navigationBars.buttons["Data Inspector"].tap()
        openFileStorage(in: app)
        XCTAssertTrue(app.buttons["inspectorPhotoArchive"].exists)
    }

    @MainActor private func launchInspectorApp(profilePhoto: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        if profilePhoto { app.launchEnvironment["USE_INSPECTOR_TEST_PHOTO"] = "1" }
        app.launch()
        return app
    }

    @MainActor private func openFileStorage(in app: XCUIApplication) {
        app.buttons.containing(.staticText, identifier: "File storage").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["File storage"].exists)
    }

    @MainActor private func openInspector(in app: XCUIApplication) {
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Data Inspector"].tap()
        XCTAssertTrue(app.navigationBars["Data Inspector"].exists)
    }
}
