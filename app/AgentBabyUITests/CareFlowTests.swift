import XCTest

final class CareFlowTests: XCTestCase {
    @MainActor
    private func openHistory(in app: XCUIApplication) {
        app.tabBars.buttons["Guide"].tap()
        app.buttons["See what happened last"].tap()
    }

    @MainActor
    func testQuietBottleDetailsAndSearchableNursing() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        let amount = app.textFields["Amount"]
        amount.tap()
        amount.typeText("80")
        app.buttons["More details"].tapAfterDismissingKeyboard(in: app)
        let milk = app.textFields["Milk type"]
        milk.tap()
        milk.typeText("Formula")
        let offered = app.textFields["Amount offered (mL)"]
        offered.tap()
        offered.typeText("100")
        app.buttons["Done"].tapAfterDismissingKeyboard(in: app)
        XCTAssertEqual(app.textFields["Amount"].value as? String, "80")
        app.buttons["Confirm entry"].tap()

        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        let search = app.textFields["Search activities"]
        search.tap()
        search.typeText("nurs")
        XCTAssertFalse(app.buttons["Bottle"].exists)
        app.buttons["Nursing"].tapAfterDismissingKeyboard(in: app)
        app.buttons["Confirm entry"].tap()
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-nursing").count, 1)
        let bottle = app.descendants(matching: .any).matching(identifier: "careRecord-bottle").firstMatch
        XCTAssertTrue(bottle.label.contains("80 mL"))
        XCTAssertTrue(bottle.label.contains("100 mL"))
        XCTAssertTrue(bottle.label.contains("Formula"))
        app.buttons["Sleep"].tap()
        XCTAssertFalse(bottle.exists)
        app.buttons["Feeds"].tap()
        XCTAssertTrue(bottle.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "careRecord-nursing").firstMatch.exists)
    }

    @MainActor
    func testTimelineHandoffShowsTimerAndAgreedCheckIn() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Start nap timer"].tap()
        app.buttons["More actions"].tap()
        app.buttons["Schedule check-in"].tap()
        app.textFields["Check-in name"].tap()
        app.textFields["Check-in name"].typeText("Shift handoff")
        app.buttons["Confirm check-in"].tapAfterDismissingKeyboard(in: app)
        XCTAssertTrue(app.tabBars.buttons["Timeline"].isSelected)
        let timer = app.staticTexts["Nap timer running"]
        let checkIn = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Shift handoff")).firstMatch
        XCTAssertTrue(timer.exists && checkIn.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Timeline handoff"
        shot.lifetime = .keepAlways
        add(shot)
        checkIn.tap()
        app.buttons["Complete check-in"].tap()
        XCTAssertTrue(checkIn.waitForNonExistence(timeout: 3))
        XCTAssertTrue(timer.exists)
    }

    @MainActor
    func testTrackSuggestionsDistinguishQuestionsFromLogging() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let field = app.textFields["homeNote"]
        XCTAssertFalse(app.buttons["suggest-Log a diaper"].exists)
        field.tap()
        XCTAssertFalse(app.buttons["suggest-What should I do now?"].exists)
        let recall = app.buttons["suggest-What happened last?"]
        XCTAssertGreaterThanOrEqual(recall.frame.width, 48)
        XCTAssertGreaterThanOrEqual(recall.frame.height, 48)
        recall.tap()
        XCTAssertEqual(field.value as? String, "What happened last?")
        field.typeText("\n")
        XCTAssertTrue(app.staticTexts["I don’t see an entry for that in my History yet."].waitForExistence(timeout: 40))
        field.tap()
        app.buttons["suggest-Log a diaper"].tap()
        XCTAssertEqual(field.value as? String, "Log a diaper")
        XCTAssertFalse(app.staticTexts["Log a diaper"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Track live diaper completions"
        shot.lifetime = .keepAlways
        add(shot)
        let dryCheck = app.buttons["suggest-Dry check"]
        XCTAssertGreaterThanOrEqual(dryCheck.frame.width, 48)
        XCTAssertGreaterThanOrEqual(dryCheck.frame.height, 48)
        dryCheck.tap()
        XCTAssertEqual(field.value as? String, "Log a diaper Dry check")
        field.typeText("\n")
        XCTAssertTrue(app.staticTexts["Entry saved."].waitForExistence(timeout: 40))
        XCTAssertFalse(app.buttons["Review draft"].exists)

    }

    @MainActor
    func testHourlyCalendarSampleIsReadOnly() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Sample calendar"].waitForExistence(timeout: 5))
        let upcoming = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Pack a bottle for the morning")).firstMatch
        XCTAssertTrue(upcoming.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Day calendar with sample events"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Feeds"].tap()
        let bottle = app.buttons.matching(identifier: "careRecord-bottle").firstMatch
        XCTAssertTrue(bottle.waitForExistence(timeout: 3))
        bottle.tap()
        XCTAssertTrue(app.staticTexts["Sample event"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Bottle"].exists)
        app.buttons["Done"].tap()
        app.buttons["Feeds"].tap()
        app.buttons["Week"].tap()
        app.switches["Compact"].tap()
        XCTAssertEqual(app.switches["Compact"].value as? String, "1")
        let weekday = Calendar.current.component(.weekday, from: .now)
        let lane = app.buttons["compactDay-\(weekday)"]
        XCTAssertTrue((lane.value as? String ?? "").contains("Current time"))
        let weekShot = XCTAttachment(screenshot: app.screenshot())
        weekShot.name = "Compact sample week"
        weekShot.lifetime = .keepAlways
        add(weekShot)
        app.buttons["Previous period"].tap()
        XCTAssertTrue(app.buttons["Today"].exists)
        app.buttons["Today"].tap()
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testSavedCorrectionAndDatedHandoff() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        func submit(_ words: String) {
            composer.tap()
            composer.typeText(words + "\n")
            let receipt = words.hasPrefix("Correct") ? "Entry updated." : "Entry saved."
            XCTAssertTrue(app.staticTexts[receipt].waitForExistence(timeout: 60))
            XCTAssertFalse(app.buttons["Review draft"].exists)
        }
        submit("80 mL bottle")
        app.buttons["View handoff"].tap()
        XCTAssertTrue(app.navigationBars["Caregiver handoff"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["80 mL"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.tabBars.buttons["Timeline"].isSelected)
        app.tabBars.buttons["Chat"].tap()
        submit("Correct the last bottle to 90 mL")
        app.tabBars.buttons["Timeline"].tap()
        app.buttons["Week"].tap()
        let entries = app.buttons.matching(identifier: "careRecord-bottle")
        XCTAssertEqual(entries.count, 1, entries.debugDescription)
        XCTAssertTrue(entries.firstMatch.label.contains("90 mL"))
        let corrected = XCTAttachment(screenshot: app.screenshot())
        corrected.name = "Corrected care beside original handoff"
        corrected.lifetime = .keepAlways
        add(corrected)
        let handoff = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Caregiver handoff ·")).firstMatch
        handoff.tap()
        let snapshot = app.descendants(matching: .any)["handoffSnapshotDetails"].firstMatch
        XCTAssertTrue(snapshot.staticTexts["80 mL"].waitForExistence(timeout: 4))
        XCTAssertFalse(snapshot.staticTexts["90 mL"].exists)
    }

    @MainActor
    func testReturnKeepsConversationAndSavedEntryAvailable() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        for message in ["Hello", "70 mL bottle", "Correct the last bottle to 80 mL", "When was my last bottle?"] {
            composer.tap()
            composer.typeText(message + "\n")
            XCTAssertTrue(app.staticTexts[message].exists)
            XCTAssertTrue(composer.isHittable)
            XCTAssertFalse(app.buttons["Confirm entry"].exists)
            XCTAssertTrue(app.staticTexts["Pip is replying…"].waitForNonExistence(timeout: 40))
        }
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "80 mL")).firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Typed conversation"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        XCTAssertFalse(app.buttons["Review draft"].exists)
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-bottle").count, 1)
    }

    @MainActor
    func testChatAndMultimodalCapture() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["SIMULATE_UNAVAILABLE_CAMERA"] = "1"
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        XCTAssertFalse(app.staticTexts["Camera unavailable"].exists)
        let note = app.textFields["homeNote"]
        note.tap()
        note.typeText("When was my last bottle?\n")
        XCTAssertTrue(app.staticTexts["I don’t see an entry for that in my History yet."].waitForExistence(timeout: 5))
        app.buttons["More actions"].tap()
        app.buttons["Sample bottle"].tap()
        let chat = XCTAttachment(screenshot: app.screenshot())
        chat.name = "Chat redesign"
        chat.lifetime = .keepAlways
        add(chat)
        app.buttons["More actions"].tap()
        app.buttons["Voice sample"].tap()
        app.buttons["Test voice capture"].tap()
        XCTAssertTrue(app.staticTexts["Breast milk"].exists)
        XCTAssertTrue(app.staticTexts["30 mL"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Capture redesign"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["Confirm"].tap()
        XCTAssertTrue(app.buttons["Exit multimodal mode"].exists)
        XCTAssertFalse(app.buttons["Confirm"].exists)
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "careRecord-bottle").count, 1)
        XCTAssertTrue(app.buttons["Start multimodal mode"].exists)
        XCTAssertFalse(app.buttons["Exit multimodal mode"].exists)
        app.tabBars.buttons["Chat"].tap()
        XCTAssertTrue(app.buttons["Start multimodal mode"].exists)
    }

    @MainActor
    func testProfileNameAndChatSurviveRelaunch() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["Add details"].tap()
        let name = app.textFields["Baby name"]
        name.tap()
        name.typeText("Maya")
        app.buttons["Save details"].tapAfterDismissingKeyboard(in: app)
        let note = app.textFields["homeNote"]
        note.tap()
        note.typeText("When was my last feed?\n")
        app.terminate()
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = nil
        app.launch()
        XCTAssertTrue(app.staticTexts["Maya"].exists)
        XCTAssertTrue(app.staticTexts["When was my last feed?"].exists)
        XCTAssertTrue(app.buttons["Add an entry"].exists)
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testSimulatorResetRequiresConfirmation() {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Sample bottle"].tap()
        app.buttons["More actions"].tap()
        let reset = app.buttons["Reset everything"]
        reset.tap()
        app.buttons["Cancel"].tap()
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["observation-bottle"].exists)
        app.buttons["More actions"].tap()
        reset.tap()
        app.buttons["Clear simulator data"].tap()
        XCTAssertTrue(app.textFields["homeNote"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["observation-bottle"].exists)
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
        XCTAssertEqual(tabs.allElementsBoundByIndex.map(\.label), ["Chat", "Timeline", "Guide", "Memory", "Settings"])
        XCTAssertTrue(tabs["Chat"].isSelected)
        app.buttons["More actions"].tap()
        app.buttons["Sample bottle"].tap()
        app.buttons["observation-bottle"].tap()
        tabs["Timeline"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        tabs["Memory"].tap()
        XCTAssertTrue(app.buttons["Save routine"].exists)
        openHistory(in: app)
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
        tabs["Settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["themePicker"].firstMatch.exists)
        tabs["Chat"].tap()
        XCTAssertTrue(app.textFields["homeNote"].exists)
        XCTAssertFalse(app.buttons["Save feed"].exists)
    }

    @MainActor
    func testStandingPipStaysAboveNameAndAnimatesAtLargeTextSize() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let identity = app.descendants(matching: .any)["pipIdentity"].firstMatch
        XCTAssertTrue(identity.waitForExistence(timeout: 5))
        let name = identity.staticTexts["agentbaby"]
        XCTAssertTrue(name.exists)
        XCTAssertEqual(name.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(name.frame.minY - identity.frame.minY, 48)
        let first = try XCTUnwrap(identity.screenshot().image.pngData())
        if !UIAccessibility.isReduceMotionEnabled {
            let moves = NSPredicate { _, _ in identity.screenshot().image.pngData() != first }
            let movement = XCTNSPredicateExpectation(predicate: moves, object: nil)
            await fulfillment(of: [movement], timeout: 6)
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Standing Pip on Track at large text size"
        shot.lifetime = .keepAlways
        add(shot)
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
        XCTAssertTrue(app.buttons["Start multimodal mode"].isHittable)
        let later = app.buttons["Later"]
        let overflow = app.scrollViews["trackPromptOverflow"]
        if !later.isHittable && overflow.exists { overflow.swipeUp() }
        XCTAssertTrue(later.isHittable)
        XCTAssertLessThanOrEqual(later.frame.maxY, app.textFields["homeNote"].frame.minY)
        later.tap()
        XCTAssertTrue(app.buttons["Add details"].waitForNonExistence(timeout: 3))
        let header = app.descendants(matching: .any)["pipIdentity"].firstMatch
        let name = app.staticTexts["agentbaby"].firstMatch
        XCTAssertTrue(header.exists)
        XCTAssertTrue(name.exists)
        XCTAssertLessThanOrEqual(header.frame.maxY, name.frame.maxY + 5)
        XCTAssertFalse(overflow.exists)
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
            XCTAssertTrue(app.buttons["observation-bottle"].waitForExistence(timeout: 5))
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
        app.tabBars.buttons["Chat"].tap()
        detect()
        app.buttons["observation-bottle"].tap()
        app.buttons["Discard"].tap()
        detect()
        app.buttons["observation-bottle"].tap()
        let amount = app.textFields["Amount (optional)"]
        amount.tap()
        amount.typeText("80")
        app.buttons["Save feed"].tapAfterDismissingKeyboard(in: app)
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
    func testBatchSendAndUndo() {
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
        note.typeText("\n")

        XCTAssertFalse(app.buttons["Review draft"].exists)
        XCTAssertTrue(app.staticTexts["2 entries saved."].waitForExistence(timeout: 60))
        openHistory(in: app)
        let bottle = app.descendants(matching: .any).matching(identifier: "careRecord-bottle")
        let diaper = app.descendants(matching: .any).matching(identifier: "careRecord-diaper")
        XCTAssertEqual(bottle.count, 1)
        XCTAssertEqual(diaper.count, 1)
        XCTAssertTrue(bottle.firstMatch.label.contains("70 mL"))
        XCTAssertTrue(diaper.firstMatch.label.contains("Wet"))
        app.buttons["Undo last log"].tap()
        XCTAssertTrue(app.staticTexts["Confirmed entries will appear here."].exists)
    }

    @MainActor
    func testCompactWeekListsOverlappingSavedEvents() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        if app.buttons["Later"].exists { app.buttons["Later"].tap() }
        for (kind, amount) in [("Bottle", "80"), ("Diaper", ""), ("Bottle", "90")] {
            app.buttons["More actions"].tap()
            app.buttons["Manual entry"].tap()
            app.buttons[kind].tap()
            if !amount.isEmpty {
                app.textFields["Amount"].tap()
                app.textFields["Amount"].typeText(amount)
            }
            app.buttons["Confirm entry"].tapAfterDismissingKeyboard(in: app)
            XCTAssertTrue(app.buttons["View handoff"].waitForExistence(timeout: 3))
        }
        app.tabBars.buttons["Timeline"].tap()
        app.buttons["Week"].tap()
        app.switches["Compact"].tap()
        XCTAssertEqual(app.switches["Compact"].value as? String, "1")
        let weekday = Calendar.current.component(.weekday, from: .now)
        let lane = app.buttons["compactDay-\(weekday)"]
        XCTAssertTrue(lane.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(lane.frame.height, 48)
        XCTAssertTrue((lane.value as? String ?? "").hasPrefix("3 events"))
        lane.tap()
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription]) { issue in
            // This audit is scoped to the overlapping event rows under review.
            guard let element = issue.element else { return false }
            return !element.identifier.hasPrefix("careRecord-")
        }
        for (identifier, title, detail) in [("careRecord-bottle", "Bottle", "80 mL"), ("careRecord-diaper", "Diaper", ""), ("careRecord-bottle", "Bottle", "90 mL")] {
            let row = detail.isEmpty ? app.buttons[identifier] : app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, detail)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(row.frame.height, 48)
            XCTAssertGreaterThanOrEqual(row.frame.width, 48)
            XCTAssertTrue(row.label.contains(title))
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 3))
            app.navigationBars.buttons["Day events"].tap()
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Compact overlapping events list"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["compactDay-\(weekday)"].exists)
    }

    @MainActor
    func testCompactWeekSampleListAtNarrowWidth() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false
        app.tabBars.buttons["Timeline"].tap()
        app.buttons["Week"].tap()
        app.switches["Compact"].tap()
        let weekday = Calendar.current.component(.weekday, from: .now)
        let lane = app.buttons["compactDay-\(weekday)"]
        XCTAssertTrue(lane.waitForExistence(timeout: 5))
        lane.tap()
        for (identifier, title) in [("careRecord-bottle", "Bottle"), ("careRecord-nap", "Night sleep")] {
            let row = app.buttons.matching(identifier: identifier).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(row.frame.height, 48)
            XCTAssertGreaterThanOrEqual(row.frame.width, 48)
            row.tap()
            XCTAssertTrue(app.staticTexts["Sample event"].exists)
            app.navigationBars.buttons["Day events"].tap()
        }
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription]) { issue in
            guard let element = issue.element else { return false }
            return !element.identifier.hasPrefix("careRecord-")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "375 point Compact event list"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testCaptureRecoveryKeepsDetailsAndStopsSensors() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-testLiveMicrophone"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Voice sample"].tap()
        let sample = app.textFields["Voice sample"]
        sample.tap()
        sample.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Breast milk, 30 mL, left".count) + "80 mL formula bottle and a wet diaper")
        app.buttons["Test voice capture"].tapAfterDismissingKeyboard(in: app)
        XCTAssertTrue(app.staticTexts["Camera unavailable"].waitForExistence(timeout: 5))
        let recovery = XCTAttachment(screenshot: app.screenshot())
        recovery.name = "Capture recovery actions"
        recovery.lifetime = .keepAlways
        add(recovery)
        app.buttons["captureTypeInstead"].tap()
        XCTAssertTrue(app.navigationBars["Edit entry"].waitForExistence(timeout: 5))
        let amount = app.textFields["Amount"]
        XCTAssertTrue(amount.exists)
        XCTAssertEqual(amount.value as? String, "80")
        let recovered = XCTAttachment(screenshot: app.screenshot())
        recovered.name = "Recovered bottle details"
        recovered.lifetime = .keepAlways
        add(recovered)
        app.buttons["Done"].tap()
        XCTAssertFalse(app.buttons["Exit multimodal mode"].exists)
        XCTAssertFalse(app.staticTexts["Listening"].exists)
        app.buttons["Close"].tap()
        let note = app.textFields["homeNote"]
        XCTAssertEqual(note.value as? String, "80 mL formula bottle and a wet diaper")
        app.buttons["Resume review"].tap()
        app.buttons["Confirm all entries"].tap()
        app.tabBars.buttons["Timeline"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "careRecord-bottle").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "careRecord-diaper").count, 1)
    }

    @MainActor
    func testMicrophoneUnavailableStillOffersCameraAndManualRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel", "-testLiveCamera"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["Start multimodal mode"].tap()
        XCTAssertTrue(app.staticTexts["Live camera"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Retry"].exists)
        app.buttons["captureManualEntry"].tap()
        XCTAssertTrue(app.navigationBars["Manual entry"].waitForExistence(timeout: 5))
        app.buttons["Diaper"].tap()
        XCTAssertFalse(app.buttons["Exit multimodal mode"].exists)
        XCTAssertTrue(app.buttons["Confirm entry"].exists)
    }

    @MainActor
    func testTypeRecoveryKeepsTheComposerDraft() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let note = app.textFields["homeNote"]
        note.tap()
        note.typeText("A quiet draft")
        app.buttons["Start multimodal mode"].tapAfterDismissingKeyboard(in: app)
        app.buttons["captureTypeInstead"].tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "A quiet draft")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.buttons["Exit multimodal mode"].exists)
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
        XCTAssertTrue(app.staticTexts["Camera unavailable"].waitForExistence(timeout: 5))
        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.width, 48)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 48)
        let typeInstead = app.buttons["captureTypeInstead"]
        XCTAssertTrue(typeInstead.isHittable)
        XCTAssertGreaterThanOrEqual(typeInstead.frame.height, 48)
        app.buttons["captureManualEntry"].tap()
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
        app.buttons["Save details"].tapAfterDismissingKeyboard(in: app)
        XCTAssertTrue(app.buttons["More actions"].waitForExistence(timeout: 5))
        app.buttons["More actions"].tap()
        app.buttons["Baby details"].tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        XCTAssertEqual(weight.value as? String, "4")
    }

    @MainActor
    func testYesterdayExamplesHaveOneTimestampPerExchange() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        continueAfterFailure = false

        let thread = app.scrollViews["trackConversation"]
        XCTAssertTrue(thread.staticTexts["70 mL expressed milk just now."].waitForExistence(timeout: 5))
        let stamps = thread.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Yesterday"))
        XCTAssertEqual(stamps.count, 5)
        XCTAssertFalse(thread.staticTexts["Sample"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Forest Track sample conversation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testTrackPromptsStayPinnedAndPageHorizontally() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        app.buttons["Confirm entry"].tap()

        let rail = app.scrollViews["trackPromptCarousel"]
        XCTAssertTrue(rail.waitForExistence(timeout: 4))
        let identity = app.descendants(matching: .any)["pipIdentity"].firstMatch
        let name = identity.staticTexts["agentbaby"]
        XCTAssertTrue(name.exists)
        XCTAssertEqual(name.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(name.frame.minY - identity.frame.minY, 48)
        XCTAssertLessThanOrEqual(name.frame.maxY, rail.frame.minY)
        let profile = app.descendants(matching: .any)["profilePromptCard"]
        XCTAssertEqual(app.frame.maxX - profile.frame.minX, 10, accuracy: 1)
        XCTAssertLessThanOrEqual(rail.frame.maxY - app.frame.minY, app.frame.height / 3 + 1)
        XCTAssertGreaterThanOrEqual(app.staticTexts["Next up"].frame.minY, rail.frame.minY)
        XCTAssertLessThanOrEqual(app.buttons["Dismiss"].frame.maxY, rail.frame.maxY)
        let viewport = app.scrollViews["trackConversation"]
        XCTAssertEqual(viewport.frame.minY, app.frame.minY, accuracy: 1)
        XCTAssertEqual(viewport.frame.maxY, app.frame.maxY, accuracy: 1)
        let top = rail.frame.minY
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Pinned Track prompts"
        shot.lifetime = .keepAlways
        add(shot)
        app.swipeUp()
        XCTAssertEqual(rail.frame.minY, top, accuracy: 1)
        rail.swipeLeft()
        XCTAssertTrue(app.buttons["Later"].isHittable)
        app.buttons["Later"].tap()
        XCTAssertFalse(rail.exists)
        app.buttons["Dismiss"].tap()
        XCTAssertFalse(app.staticTexts["Next up"].exists)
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
