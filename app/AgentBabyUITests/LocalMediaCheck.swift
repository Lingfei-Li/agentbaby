import XCTest
final class LocalMediaCheck: XCTestCase {
    @MainActor func testMacInputs() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AGENTBABY_LIVE_CAPTURE"] == "1",
                          "Requires a Mac camera, microphone, and spoken bottle and diaper test phrase.")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        let enter = app.buttons["Start multimodal mode"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enter.tap()
        let live = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["Live camera", "Possible bottle", "Possible diaper"])).firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 120))
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 90))
        print("Speak the test phrase now: Baby had a bottle and then a wet diaper.")
        XCTAssertTrue(app.buttons["Confirm"].waitForExistence(timeout: 35))
        XCTAssertTrue(app.staticTexts["Bottle"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Diaper"].waitForExistence(timeout: 10))
        // Export only the opaque controls so the Mac camera image stays private.
        let stop = app.buttons["Exit multimodal mode"]
        let screenshot = app.screenshot().image
        let strip = CGRect(x: stop.frame.midX - 10, y: stop.frame.midY - 10,
                          width: app.frame.maxX - stop.frame.midX - 36, height: 20)
        let scale = screenshot.size.width * screenshot.scale / app.frame.width
        if let image = screenshot.cgImage?.cropping(to: strip.applying(.init(scaleX: scale, y: scale)).integral) {
            let attachment = XCTAttachment(image: UIImage(cgImage: image))
            attachment.name = "Live simulator microphone"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        stop.tap()
        XCTAssertTrue(enter.exists)
    }
}
