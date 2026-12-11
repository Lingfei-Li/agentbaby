import XCTest

final class OrientationTests: XCTestCase {
    @MainActor
    func testChatAndSheetStayPortraitWhenDeviceRotates() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-testUnavailableModel"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        continueAfterFailure = false

        device.orientation = .landscapeLeft
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
        XCTAssertTrue(app.textFields["homeNote"].isHittable)

        app.buttons["More actions"].tap()
        device.orientation = .landscapeRight
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
        XCTAssertTrue(app.buttons["Manual entry"].isHittable)
    }
}
