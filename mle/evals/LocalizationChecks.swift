import Foundation

enum LocalizationChecks {
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    @MainActor
    static func run(using provider: any PipReplyProvider) async throws {
        let suite = "language-launch-fixture-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let originalArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer {
            defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.setVolatileDomain([
            AppLocalization.interfacePreference: "es",
            AppLocalization.speechPreference: "zh-Hant",
            "unrelated_fixture": "preserved"
        ], forName: UserDefaults.argumentDomain)
        AppLocalization.consumeLanguageLaunchOverrides(in: defaults)
        guard defaults.string(forKey: AppLocalization.interfacePreference) == "es",
              defaults.string(forKey: AppLocalization.speechPreference) == "zh-Hant",
              defaults.volatileDomain(forName: UserDefaults.argumentDomain)[AppLocalization.interfacePreference] == nil,
              defaults.volatileDomain(forName: UserDefaults.argumentDomain)["unrelated_fixture"] as? String == "preserved" else {
            throw Failure("Language fixtures were not consumed independently.")
        }
        defaults.set("zh-Hans", forKey: AppLocalization.interfacePreference)
        AppLocalization.consumeLanguageLaunchOverrides(in: defaults)
        guard defaults.string(forKey: AppLocalization.interfacePreference) == "zh-Hans" else {
            throw Failure("A consumed Spanish launch fixture still locked language selection.")
        }
        defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)

        let locales: [([String], AppLanguage)] = [
            (["fr-FR", "es-MX", "en"], .spanish), (["zh-CN"], .simplifiedChinese),
            (["zh-SG"], .simplifiedChinese), (["zh-TW"], .traditionalChinese), (["zh-HK"], .traditionalChinese),
            (["zh-MO"], .traditionalChinese), (["zh-Hant-CN"], .traditionalChinese), (["zh-Hans-HK"], .simplifiedChinese),
            (["ja-JP", "ru"], .english), (["en-GB", "es-ES"], .english)
        ]
        for (preferences, expected) in locales where AppLanguage.resolve(preferences) != expected {
            throw Failure("Incorrect language for \(preferences)")
        }
        guard AppLocalization.interfaceLanguage(selection: "es", preferred: ["en"]) == .spanish,
              AppLocalization.speechLocale(selection: "zh-Hant", interfaceLanguage: .spanish).identifier == "zh-TW",
              AppLocalization.speechLocale(selection: AppLocalization.automatic, interfaceLanguage: .spanish).identifier == "es-ES" else {
            throw Failure("Interface and speech choices were coupled.")
        }
        for language in AppLanguage.allCases {
            let preservesNames = AppLocalization.$replyLanguage.withValue(language) {
                AppLocalization.identityName("Luna") == "Luna" &&
                    AppLocalization.identityName("agentbaby") == "agentbaby" &&
                    AppLocalization.identityName("宝宝 Luna") == "宝宝 Luna"
            }
            guard preservesNames else { throw Failure("A saved baby name was translated.") }
        }
        let decimalIsLocalized = AppLocalization.$replyLanguage.withValue(.spanish) {
            AppLocalization.decimal("62,5") == Decimal(string: "62.5") &&
                AppLocalization.decimal("62.5") == Decimal(string: "62.5") &&
                AppLocalization.decimal("62,5 mL") == nil &&
                AppLocalization.decimal("1.000") == nil &&
                AppLocalization.number(Decimal(string: "62.5")!) == "62,5"
        }
        guard decimalIsLocalized else { throw Failure("Spanish decimals failed.") }

        let root = URL.temporaryDirectory.appending(path: "pip-languages-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CareStore(storageDirectory: root)
        let time = Date(timeIntervalSince1970: 1_790_000_000)
        let examples: [(AppLanguage, String, CareKind)] = [
            (.simplifiedChinese, "宝宝喝了６０毫升", .bottle),
            (.simplifiedChinese, "换了湿尿布", .diaper),
            (.simplifiedChinese, "左侧亲喂了 8 分钟", .nursing),
            (.simplifiedChinese, "刚午睡结束了 30 分钟", .nap),
            (.traditionalChinese, "寶寶喝了 65 毫升", .bottle),
            (.traditionalChinese, "換了濕尿布", .diaper),
            (.traditionalChinese, "右側親餵了 8 分鐘", .nursing),
            (.traditionalChinese, "剛午睡結束了 30 分鐘", .nap),
            (.spanish, "Bebió 62,5 mL de leche materna.", .bottle),
            (.spanish, "Cambié un pañal mojado.", .diaper),
            (.spanish, "Mamó del pecho izquierdo durante 8 minutos.", .nursing),
            (.spanish, "Acaba de terminar una siesta de 30 minutos.", .nap),
            (.spanish, "60 mL bottle", .bottle),
            (.spanish, "Registrar una toma Biberón 65 mL", .bottle),
            (.traditionalChinese, "記錄尿布 濕", .diaper)
        ]
        for (language, input, kind) in examples {
            try await AppLocalization.$replyLanguage.withValue(language) {
                let line = ChatLine(date: time, caregiver: true, text: input)
                let reply = ChatLine(caregiver: false, text: "")
                try store.beginMessage(line, reply: reply)
                let request = PipRequest(conversation: [.init(role: .caregiver, text: input)], lastEntryKind: nil)
                let response = try await provider.reply(to: request)
                let count = store.entries.count
                try PipConversation.finish(response, in: store, line: line, replyID: reply.id)
                let new = store.lastChatEntry
                guard store.entries.count == count + 1, let new, new.kind == kind,
                      store.lastChatLine?.verifiedTrackingReply == true else {
                    throw Failure("Unexpected write outcome for \(input).")
                }
                if kind == .nap, new.end != time || new.date != time.addingTimeInterval(-1_800) {
                    throw Failure("An explicitly completed nap lost its timing.")
                }
            }
        }

        let groups: [(AppLanguage, String)] = [
            (.simplifiedChinese, "喝了 70 mL 奶，换了湿尿布。"),
            (.traditionalChinese, "喝了 70 mL 奶，換了濕尿布。"),
            (.spanish, "Tomó 70 mL de biberón y cambié un pañal mojado.")
        ]
        for (language, input) in groups {
            try await AppLocalization.$replyLanguage.withValue(language) {
                let line = ChatLine(date: time, caregiver: true, text: input)
                let reply = ChatLine(caregiver: false, text: "")
                let count = store.entries.count
                try store.beginMessage(line, reply: reply)
                let request = PipRequest(conversation: [.init(role: .caregiver, text: input)], lastEntryKind: nil)
                try await PipConversation.finish(provider.reply(to: request), in: store, line: line, replyID: reply.id)
                guard store.entries.count == count + 2, store.canUndo(receipt: reply.id) else {
                    throw Failure("Grouped logging did not commit together for \(input).")
                }
            }
        }

        let recall: [(String, PipLookup)] = [
            ("¿Qué pasó la última vez?", .latestEvent),
            ("¿Qué hay en los próximos 30 minutos?", .upcomingCheckIns),
            ("¿Cuándo fue mi última toma?", .latestFeed),
            ("上次的奶瓶喂养是什么时候？", .latestBottle),
            ("上次的尿布記錄是什麼時候？", .latestDiaper)
        ]
        for (input, expected) in recall {
            guard case .lookup(let actual) = LocalizedCareInput.reply(to: input, previous: nil), actual == expected else {
                throw Failure("The localized read-only prompt routed incorrectly for \(input).")
            }
        }

        let uncertain: [(AppLanguage, String)] = [
            (.english, "Did I give the 80 mL bottle?"),
            (.english, "I did not give the 80 mL bottle."),
            (.english, "I will feed 80 mL from a bottle tonight."),
            (.simplifiedChinese, "宝宝喝了80毫升吗"),
            (.simplifiedChinese, "宝宝没有喝80毫升"),
            (.simplifiedChinese, "检查了湿尿布"),
            (.simplifiedChinese, "刚检查了湿尿布"),
            (.simplifiedChinese, "湿尿布"),
            (.simplifiedChinese, "睡了30分钟"),
            (.simplifiedChinese, "宝宝吃奶了"),
            (.traditionalChinese, "寶寶喝了80毫升嗎"),
            (.traditionalChinese, "寶寶沒有喝80毫升"),
            (.traditionalChinese, "檢查了濕尿布"),
            (.traditionalChinese, "剛檢查了濕尿布"),
            (.traditionalChinese, "濕尿布"),
            (.traditionalChinese, "睡了30分鐘"),
            (.spanish, "¿Tomó 80 mL del biberón?"),
            (.spanish, "No tomó 80 mL del biberón."),
            (.spanish, "Voy a usar 80 mL."),
            (.spanish, "Quiero usar 80 mL."),
            (.spanish, "Mañana puedo usar 80 mL."),
            (.spanish, "Revisé el pañal mojado."),
            (.spanish, "Pañal mojado."),
            (.spanish, "Durmió 30 minutos."),
            (.spanish, "Tomó 1.000 mL."),
            (.spanish, "Tomó 1,000 mL.")
        ]
        let wrong = PipCareDetails(kind: .bottle, amount: 80, unit: .ml, diaper: nil, minutesAgo: nil,
                                   milk: nil, side: nil, nursingMinutes: nil)
        let before = store.entries
        for (language, input) in uncertain {
            try AppLocalization.$replyLanguage.withValue(language) {
                do {
                    let result = try PipConversation.interpret(.log([wrong]), store: store, submitted: input,
                                                               previous: nil, now: time)
                    guard result.entries.isEmpty else { throw Failure("Injected write accepted for \(input).") }
                } catch PipConversation.Failure.unsupportedWrite {}
            }
            if language != .english, let response = LocalizedCareInput.reply(to: input, previous: nil),
               case .log = response {
                throw Failure("Uncertain local text routed to a care write for \(input).")
            }
        }

        for (language, input) in [(AppLanguage.simplifiedChinese, "其实是 75 mL"),
                                  (.traditionalChinese, "其實是 75 mL"), (.spanish, "En realidad, 75 mL")] {
            try await AppLocalization.$replyLanguage.withValue(language) {
                let response = try await provider.reply(to: .init(conversation: [.init(role: .caregiver, text: input)],
                                                                 lastEntryKind: .bottle))
                let previous = store.entries.first { $0.kind == .bottle }
                let interpreted = try PipConversation.interpret(response, store: store, submitted: input,
                                                                 previous: previous, now: time)
                guard interpreted.entries.first?.id == previous?.id, interpreted.entries.first?.amount == 75 else {
                    throw Failure("Correction did not preserve its record for \(input).")
                }
            }
        }
        guard store.entries == before, Set(CareStore(storageDirectory: root).entries.map(\.id)) == Set(before.map(\.id)) else {
            throw Failure("Read-only, negated, ambiguous, or staged correction input changed stored care.")
        }
        print("Localization passed \(locales.count) language resolutions, speech selection, Spanish decimals, "
              + "\(examples.count + groups.count) committed care turns, \(uncertain.count) zero-write probes, "
              + "\(recall.count) recall routes, and 3 corrections.")
    }
}
