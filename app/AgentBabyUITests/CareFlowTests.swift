import XCTest

final class CareFlowTests: XCTestCase {
    @MainActor
    private func openHistory(in app: XCUIApplication) {
        app.tabBars.buttons["Guide"].tap()
        app.buttons["See what happened last"].tap()
    }

    @MainActor
    func testPrototypeTabOrderAndNavigation() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let tabs = app.tabBars.buttons
        XCTAssertEqual(tabs.allElementsBoundByIndex.map(\.label), ["Track", "Timeline", "Memory", "Guide", "Settings"])
        XCTAssertTrue(tabs["Track"].isSelected)
        app.buttons["More actions"].tap()
        app.buttons["Sample bottle"].tap()
        app.buttons["Log a feed"].tap()
        tabs["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        tabs["Memory"].tap()
        XCTAssertTrue(app.buttons["Save routine"].exists)
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        tabs["Settings"].tap()
        XCTAssertTrue(app.switches["Night appearance"].exists)
        tabs["Track"].tap()
        XCTAssertTrue(app.textFields["homeNote"].exists)
        XCTAssertFalse(app.buttons["Save feed"].exists)
    }

    @MainActor
    func testCaptureAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        XCTAssertTrue(app.buttons["More actions"].isHittable)
        XCTAssertTrue(app.textFields["homeNote"].isHittable)
        XCTAssertTrue(app.buttons["Tap to talk"].isHittable)
        let later = app.buttons["Later"]
        if !later.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(later.isHittable)
        later.tap()
        XCTAssertTrue(app.buttons["Add details"].waitForNonExistence(timeout: 3))
        for tab in app.tabBars.buttons.allElementsBoundByIndex {
            XCTAssertTrue(tab.isHittable)
            XCTAssertGreaterThanOrEqual(tab.frame.width, 48)
            XCTAssertGreaterThanOrEqual(tab.frame.height, 48)
        }
    }

    @MainActor
    func testBottleObservationToConfirmedFeed() {
        let app = XCUIApplication()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchArguments += ["-uiTesting"]
        app.launch()
        continueAfterFailure = false
        func detect() {
            app.buttons["More actions"].tap()
            app.buttons["Sample bottle"].tap()
            XCTAssertTrue(app.buttons["Log a feed"].waitForExistence(timeout: 5))
        }
        detect()
        let snapshot = XCTAttachment(screenshot: app.screenshot())
        snapshot.name = "Track with bottle observation"
        snapshot.lifetime = .keepAlways
        add(snapshot)
        XCTAssertTrue(app.buttons["Add details"].exists)
        app.buttons["Not now"].tap()
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        app.tabBars.buttons["Track"].tap()
        detect()
        app.buttons["Log a feed"].tap()
        app.buttons["Discard"].tap()
        detect()
        app.buttons["Log a feed"].tap()
        let amount = app.textFields["Amount (optional)"]
        amount.tap()
        amount.typeText("80")
        app.buttons["Save feed"].tap()
        for tab in ["Timeline", "History"] {
            if tab == "History" { openHistory(in: app) } else { app.tabBars.buttons[tab].tap() }
            let feed = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
            XCTAssertEqual(feed.count, 1)
            XCTAssertTrue(feed.firstMatch.label.contains("80 mL"))
        }
        app.buttons["Undo last log"].tap()
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testBatchCorrectionConfirmationAndUndo() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        let note = app.textFields["homeNote"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("70 mL bottle and a wet diaper")
        XCTAssertEqual(note.value as? String, "70 mL bottle and a wet diaper")
        app.buttons["Send note"].tap()

        let correct = app.buttons["Type a correction"]
        XCTAssertTrue(correct.waitForExistence(timeout: 5))
        correct.tap()
        let correction = app.textFields["Amount correction"]
        XCTAssertTrue(correction.waitForExistence(timeout: 5))
        correction.tap()
        correction.typeText("Actually, 80 mL")
        app.buttons["Apply correction"].tap()
        let bottleDraft = app.buttons["draft-0"]
        let diaperDraft = app.buttons["draft-1"]
        if !bottleDraft.waitForExistence(timeout: 5) {
            let snapshot = XCTAttachment(screenshot: app.screenshot())
            snapshot.lifetime = .keepAlways
            add(snapshot)
            XCTFail("Expected a bottle draft. \(app.debugDescription)")
        }
        XCTAssertTrue(bottleDraft.label.contains("80 mL"))
        XCTAssertTrue(diaperDraft.label.contains("Wet"))
        diaperDraft.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.buttons["Close"].tap()
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)

        app.tabBars.buttons["Track"].tap()
        app.buttons["Resume review"].tap()
        app.buttons["Confirm all entries"].tap()
        XCTAssertTrue(app.staticTexts["2 entries saved."].waitForExistence(timeout: 5))
        openHistory(in: app)
        let bottle = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
        let diaper = app.descendants(matching: .any).matching(identifier: "careRecord-diaper")
        XCTAssertEqual(bottle.count, 1)
        XCTAssertEqual(diaper.count, 1)
        XCTAssertTrue(bottle.firstMatch.label.contains("80 mL"))
        XCTAssertTrue(diaper.firstMatch.label.contains("Wet"))
        app.buttons["Undo last log"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testCameraFallbackKeepsLoggingAvailable() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["More actions"].tap()
        app.buttons["Capture item"].tap()
        XCTAssertTrue(app.staticTexts["Camera is unavailable here. You can type or enter the details manually."].waitForExistence(timeout: 5))
        app.buttons["Manual entry"].firstMatch.tap()
        let diaper = app.buttons["Diaper"]
        XCTAssertTrue(diaper.waitForExistence(timeout: 5))
        diaper.tap()
        XCTAssertTrue(app.buttons["Confirm entry"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPipDefersForOneLaunchAndProfileRemainsEditable() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        XCTAssertTrue(app.buttons["More actions"].exists)
        app.buttons["Later"].tap()
        XCTAssertFalse(app.buttons["Add details"].exists)
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["Add details"].exists)
        app.buttons["More actions"].tap()
        app.buttons["Baby details"].tap()
        let weight = app.textFields["Current weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("4")
        app.buttons["Save details"].tap()
        XCTAssertTrue(app.buttons["More actions"].waitForExistence(timeout: 5))
        app.buttons["More actions"].tap()
        app.buttons["Baby details"].tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        XCTAssertEqual(weight.value as? String, "4")
    }

    @MainActor
    func testNapTimerSurvivesRelaunchAndFinishesOnce() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        app.buttons["More actions"].tap()
        app.buttons["Start nap timer"].tap()
        XCTAssertTrue(app.staticTexts["Nap timer running"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["Finish nap"].waitForExistence(timeout: 5))
        app.buttons["Finish nap"].tap()
        app.buttons["Confirm entry"].tap()
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Finish nap"].exists)
        openHistory(in: app)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-nap").count, 1)
    }
}
