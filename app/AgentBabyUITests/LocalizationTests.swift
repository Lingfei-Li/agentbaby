import XCTest

final class LocalizationTests: XCTestCase {
    private struct Copy {
        let language: String
        let chat: String
        let timeline: String
        let guide: String
        let memory: String
        let settings: String
        let manual: String
        let more: String
        let bottle: String
        let diaper: String
        let diaperType: String
        let wet: String
        let confirm: String
        let saved: String
        let sample: String
        let account: String
        let signIn: String
        let developer: String
        let log: String
        let unavailable: String
    }

    private let english = Copy(language: "en", chat: "Chat", timeline: "Timeline", guide: "Guide", memory: "Memory",
                               settings: "Settings", manual: "Manual entry", more: "More actions", bottle: "Bottle",
                               diaper: "Diaper", diaperType: "Diaper type", wet: "Wet", confirm: "Confirm entry", saved: "Entry saved.",
                               sample: "Sample calendar", account: "Account", signIn: "Sign in",
                               developer: "Developer", log: "Developer Log", unavailable: "Care guidance is currently unavailable.")
    private let simplified = Copy(language: "zh-Hans", chat: "聊天", timeline: "时间线", guide: "指南", memory: "记忆",
                                  settings: "设置", manual: "手动记录", more: "更多操作", bottle: "奶瓶喂养",
                                  diaper: "尿布", diaperType: "尿布状态", wet: "湿", confirm: "确认记录", saved: "记录已保存。",
                                  sample: "示例日历", account: "账户", signIn: "登录",
                                  developer: "开发者", log: "开发日志", unavailable: "照护指导暂不可用。")
    private let traditional = Copy(language: "zh-Hant", chat: "聊天", timeline: "時間線", guide: "指南", memory: "記憶",
                                   settings: "設定", manual: "手動記錄", more: "更多操作", bottle: "奶瓶餵養",
                                   diaper: "尿布", diaperType: "尿布狀態", wet: "濕", confirm: "確認記錄", saved: "記錄已儲存。",
                                   sample: "示例日曆", account: "帳號", signIn: "登入",
                                   developer: "開發者", log: "開發記錄", unavailable: "照護指導暫不可用。")
    private let spanish = Copy(language: "es", chat: "Chat", timeline: "Cronología", guide: "Guía", memory: "Memoria",
                               settings: "Ajustes", manual: "Registro manual", more: "Más acciones", bottle: "Biberón",
                               diaper: "Pañal", diaperType: "Estado del pañal", wet: "Mojado", confirm: "Confirmar registro", saved: "Se guardó el registro.",
                               sample: "Calendario de ejemplo", account: "Cuenta", signIn: "Iniciar sesión",
                               developer: "Desarrollo", log: "Registro de desarrollo",
                               unavailable: "La orientación sobre cuidados no está disponible por ahora.")

    @MainActor func testEnglishSurfaces() { verify(english) }
    @MainActor func testSimplifiedChineseSurfaces() { verify(simplified) }
    @MainActor func testTraditionalChineseSurfaces() { verify(traditional) }
    @MainActor func testSpanishSurfaces() { verify(spanish) }

    @MainActor private func verify(_ copy: Copy) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-interface_language", copy.language]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launchEnvironment["USE_SAMPLE_WEEK"] = "1"
        app.launch()
        XCTAssertTrue(app.tabBars.buttons[copy.chat].waitForExistence(timeout: 12))
        let headerName = ["en": "agentbaby", "zh-Hans": "宝宝特工队", "zh-Hant": "寶寶特工隊", "es": "Escuadrón Bebé"][copy.language]!
        XCTAssertTrue(app.staticTexts[headerName].exists)
        XCTAssertTrue(app.textFields["homeNote"].exists)
        XCTAssertTrue(app.tabBars.buttons[copy.memory].exists)

        app.tabBars.buttons[copy.timeline].tap()
        XCTAssertTrue(app.staticTexts[copy.sample].waitForExistence(timeout: 5))
        app.tabBars.buttons[copy.guide].tap()
        XCTAssertEqual(app.staticTexts["guideGuidanceAvailability"].label, copy.unavailable)

        app.tabBars.buttons[copy.chat].tap()
        app.buttons[copy.more].tap()
        app.buttons[copy.manual].tap()
        XCTAssertTrue(app.buttons[copy.bottle].waitForExistence(timeout: 5))
        app.buttons[copy.diaper].tap()
        let diaperType = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", copy.diaperType)).firstMatch
        diaperType.tap()
        app.buttons[copy.wet].tap()
        XCTAssertTrue(diaperType.label.contains(copy.wet))
        XCTAssertTrue(app.buttons[copy.confirm].exists)
        app.buttons[copy.confirm].tap()
        XCTAssertTrue(app.staticTexts[copy.saved].waitForExistence(timeout: 5))

        app.tabBars.buttons[copy.settings].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, copy.unavailable)
        tapWhenVisible(app.buttons[copy.account], in: app)
        XCTAssertTrue(app.buttons[copy.signIn].waitForExistence(timeout: 5))
        app.navigationBars.buttons[copy.settings].tap()
        tapWhenVisible(app.buttons[copy.developer], in: app)
        XCTAssertTrue(app.buttons[copy.log].waitForExistence(timeout: 5))
    }

    @MainActor func testUnavailableSpeechPreservesSpanishDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-interface_language", "es", "-testUnavailableSpeech"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        let draft = app.textFields["homeNote"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        draft.tap()
        draft.typeText("Mi nota")
        let capture = app.buttons["Iniciar modo multimodal"]
        capture.tap()
        if capture.exists { capture.tap() }
        let fallback = "El reconocimiento de voz local no está disponible. Puedes escribir tu nota de cuidado."
        XCTAssertTrue(app.staticTexts[fallback].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["captureManualEntry"].exists)
        app.buttons["captureTypeInstead"].tap()
        XCTAssertEqual(draft.value as? String, "Mi nota")
    }

    @MainActor func testLanguageAndSpeechChoicesSurviveRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-interface_language", "es"]
        app.launchEnvironment["RESET_CARE_TEST_DATA"] = "1"
        app.launch()
        XCTAssertTrue(app.tabBars.buttons[spanish.settings].waitForExistence(timeout: 10))
        let draft = app.textFields["homeNote"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        draft.tap()
        draft.typeText("Draft to preserve")
        app.staticTexts["Escuadrón Bebé"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let settings = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", [english.settings, spanish.settings, simplified.settings, traditional.settings])).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        let reachable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [reachable], timeout: 5), .completed)
        settings.tap()
        let interface = app.buttons["interfaceLanguagePicker"]
        let speech = app.buttons["speechLanguagePicker"]
        let initial = XCTAttachment(screenshot: app.screenshot())
        initial.name = "Spanish Settings with globe and unsent draft"
        initial.lifetime = .keepAlways
        add(initial)
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, spanish.unavailable)
        tapWhenVisible(interface, in: app)
        app.buttons["English"].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, english.unavailable)
        tapWhenVisible(interface, in: app)
        app.buttons["Español"].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, spanish.unavailable)
        tapWhenVisible(speech, in: app)
        app.buttons["繁體中文"].tap()
        tapWhenVisible(interface, in: app)
        app.buttons["简体中文"].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, simplified.unavailable)

        XCTAssertEqual(draft.value as? String, "Draft to preserve")
        app.tabBars.buttons[simplified.chat].tap()
        XCTAssertTrue(app.staticTexts["宝宝特工队"].exists)
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launchEnvironment.removeValue(forKey: "RESET_CARE_TEST_DATA")
        app.launch()
        app.tabBars.buttons[simplified.settings].tap()
        XCTAssertTrue(speech.waitForExistence(timeout: 5))
        XCTAssertTrue((speech.value as? String)?.contains("繁體中文") == true || speech.label.contains("繁體中文"))

        tapWhenVisible(interface, in: app)
        app.buttons["繁體中文"].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, traditional.unavailable)
        tapWhenVisible(speech, in: app)
        app.buttons["跟隨應用程式語言"].tap()
        tapWhenVisible(interface, in: app)
        app.buttons["English"].tap()
        XCTAssertEqual(app.staticTexts["settingsGuidanceAvailability"].label, english.unavailable)
    }

    @MainActor private func tapWhenVisible(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
        element.tap()
    }
}
