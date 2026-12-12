import XCTest

final class DebugCenterTests: XCTestCase {
    #if !DEBUG
    @MainActor func testDeveloperLogIsUnavailableInRelease() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["Developer"].exists)
        XCTAssertFalse(app.buttons["Developer Log"].exists)
        XCTAssertFalse(app.buttons["Traces"].exists)
    }
    #endif

    @MainActor func testShowsInstalledGitRevisionOnSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()

        let commit = app.staticTexts["settingsAppVersion"]
        let timestamp = app.staticTexts["settingsCommitTimestamp"]
        for _ in 0..<3 where !commit.isHittable || !timestamp.isHittable { app.swipeUp() }
        XCTAssertTrue(commit.exists)
        XCTAssertTrue(timestamp.exists)
        XCTAssertGreaterThan(commit.frame.minY, app.buttons["Account"].frame.maxY)
        XCTAssertGreaterThan(timestamp.frame.minY, commit.frame.minY)
        XCTAssertLessThanOrEqual(timestamp.frame.maxY, app.buttons["More actions"].frame.minY)
        XCTAssertNotNil(commit.label.range(of: #"^App Ver\. [0-9a-f]{7} · .+$"#, options: .regularExpression), commit.label)
        XCTAssertNotNil(timestamp.label.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2} ([+-]\d{2}:\d{2}|Z)$"#,
                                              options: .regularExpression), timestamp.label)

        let metadata = XCTAttachment(string: "\(commit.label)\n\(timestamp.label)")
        metadata.name = "Installed Git revision"
        metadata.lifetime = .keepAlways
        add(metadata)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Settings version footer"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor func testSelectsAndPersistsInferenceModel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        let picker = app.buttons["llmInferenceModelPicker"]
        XCTAssertFalse(picker.exists)
        app.buttons["LLM"].tap()
        for model in ["API · DeepSeek V4.1 Flash", "Local · SmolLM2-360M-Instruct", "API · Kimi K3.1 Pro"] {
            picker.tap()
            app.buttons[model].tap()
            XCTAssertEqual(picker.value as? String, model)
        }

        app.terminate()
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["LLM"].tap()
        XCTAssertEqual(picker.value as? String, "API · Kimi K3.1 Pro")
        app.tabBars.buttons["Chat"].tap()
        XCTAssertTrue(app.textFields["homeNote"].isHittable)
        app.tabBars.buttons["Settings"].tap()
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["Dev API"].tap()
        XCTAssertTrue(app.staticTexts["accounts/fireworks/models/kimi-k3p1-pro"].exists)
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["App Preferences"].tap()
        let storedModel = app.descendants(matching: .any)["inspectorPreference-llm_inference_model"]
        XCTAssertEqual(storedModel.value as? String, "API · Kimi K3.1 Pro")
    }

    @MainActor func testLogsDatabaseWriteAndLiveHealthRequest() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        app.buttons["More actions"].tap()
        app.buttons["Manual entry"].tap()
        app.buttons["Bottle"].tap()
        app.buttons["Confirm entry"].tap()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons["Dev API"].tap()
        XCTAssertTrue(app.staticTexts["Guest samples require App Attest on an iPhone. Local Pip is available."].exists)
        app.buttons["Check dev gateway"].tap()
        XCTAssertTrue(app.staticTexts["Dev gateway is healthy."].waitForExistence(timeout: 20))
        app.navigationBars.buttons["Developer"].tap()
        app.buttons["Developer Log"].tap()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Developer Log"
        attachment.lifetime = .keepAlways
        add(attachment)
        let category = app.descendants(matching: .any)["developerLogCategory"].firstMatch
        category.tap()
        app.buttons["API"].tap()
        XCTAssertFalse(app.staticTexts["Write care ledger"].exists)
        app.buttons.containing(.staticText, identifier: "GET /health").firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "\"status\" : 200")).firstMatch.exists)
        app.navigationBars.buttons["Developer Log"].tap()
        category.tap()
        app.buttons["Database"].tap()
        XCTAssertFalse(app.staticTexts["GET /health"].exists)
        app.buttons.containing(.staticText, identifier: "Write care ledger").firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "\"kind\" : \"bottle\"")).firstMatch.exists)
    }

    @MainActor func testAgentActionsIncludesReadOnlyLookup() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false
        let composer = app.textFields["homeNote"]
        composer.tap()
        composer.typeText("When was my last bottle?\n")
        XCTAssertTrue(app.staticTexts["I don’t see an entry for that in my History yet."].waitForExistence(timeout: 45))
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        app.buttons.containing(.staticText, identifier: "Database").firstMatch.tap()
        app.buttons.containing(.staticText, identifier: "Agent actions").firstMatch.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Agent actions journal"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["inspectorRecord-0"].tap()
        let payload = app.staticTexts["inspectorRecordData"].label
        XCTAssertTrue(payload.contains(#""latestBottle""#))
        XCTAssertTrue(payload.contains(#""reactive""#))
        XCTAssertTrue(payload.contains(#""completed""#))
    }

    @MainActor func testListsPipToolsAndSkills() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Developer"].tap()
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "Developer menu"
        menu.lifetime = .keepAlways
        add(menu)
        app.buttons["LLM"].tap()
        XCTAssertTrue(app.buttons["Traces"].exists)
        let llmMenu = XCTAttachment(screenshot: app.screenshot())
        llmMenu.name = "Developer LLM menu"
        llmMenu.lifetime = .keepAlways
        add(llmMenu)
        app.buttons["Tools"].tap()
        let latestFeed = app.buttons["pipCapability-latestFeed"]
        XCTAssertFalse(app.buttons["pipCapability-careExtraction"].exists)
        latestFeed.tap()
        XCTAssertTrue(app.navigationBars["Latest feed"].exists)
        XCTAssertTrue(app.staticTexts["Read the latest confirmed bottle or nursing entry."].exists)
        XCTAssertTrue(app.staticTexts["Has she eaten recently?"].exists)
        app.navigationBars.buttons["Tools"].tap()
        XCTAssertTrue(latestFeed.isHittable)
        app.navigationBars.buttons["LLM"].tap()
        app.buttons["Skills"].tap()
        XCTAssertFalse(latestFeed.exists)
        let skills = app.buttons["pipCapability-careExtraction"]
        for _ in 0..<8 where !skills.isHittable { app.swipeUp() }
        XCTAssertTrue(skills.isHittable)
        let recall = app.buttons["pipCapability-recallCare"]
        for _ in 0..<5 where !recall.isHittable { app.swipeUp() }
        XCTAssertTrue(recall.isHittable)
        let recordFeed = app.buttons["pipCapability-recordFeed"]
        XCTAssertTrue(app.buttons["pipCapability-recordDiaper"].exists)
        for _ in 0..<5 where !recordFeed.isHittable { app.swipeDown() }
        recordFeed.tap()
        XCTAssertTrue(app.navigationBars["Record a feed"].exists)
        XCTAssertTrue(app.staticTexts["Baby drank a 60 mL bottle."].exists)
        XCTAssertTrue(app.staticTexts["Expected result"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", #""amount":60"#)).firstMatch.exists)
        let copyExamples = app.buttons["developerCopyCapabilityExamples"]
        copyExamples.tap()
        XCTAssertEqual(copyExamples.label, "Copied")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Pip care skills"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
