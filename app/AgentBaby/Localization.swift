import Foundation

enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case spanish = "es"

    var locale: Locale { Locale(identifier: rawValue) }

    var speechLocale: Locale {
        switch self {
        case .english: Locale(identifier: "en-US")
        case .simplifiedChinese: Locale(identifier: "zh-CN")
        case .traditionalChinese: Locale(identifier: "zh-TW")
        case .spanish: Locale(identifier: "es-ES")
        }
    }

    var name: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .spanish: "Español"
        }
    }

    static func resolve(_ preferred: [String]) -> Self {
        for preference in preferred {
            let subtags = preference.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
            switch subtags.first {
            case "en": return .english
            case "es": return .spanish
            case "zh":
                if subtags.contains("hans") { return .simplifiedChinese }
                if subtags.contains("hant") || subtags.contains(where: { ["tw", "hk", "mo"].contains($0) }) {
                    return .traditionalChinese
                }
                return .simplifiedChinese
            default: continue
            }
        }
        return .english
    }
}

enum AppLocalization {
    static let interfacePreference = "interface_language"
    static let speechPreference = "speech_language"
    static let automatic = "automatic"

    /// An in-flight turn keeps the language chosen when it was submitted.
    @TaskLocal static var replyLanguage: AppLanguage?

    static func interfaceLanguage(selection: String?, preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        selection.flatMap(AppLanguage.init(rawValue:)) ?? AppLanguage.resolve(preferred)
    }

    /// Launch fixtures choose the initial preference without locking the interactive picker.
    static func consumeLanguageLaunchOverrides(in defaults: UserDefaults = .standard) {
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        for key in [interfacePreference, speechPreference] {
            guard let selection = arguments[key] as? String else { continue }
            guard selection == automatic || AppLanguage(rawValue: selection) != nil else { continue }
            defaults.set(selection, forKey: key)
            arguments.removeValue(forKey: key)
        }
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    static var interfaceLanguage: AppLanguage {
        interfaceLanguage(selection: UserDefaults.standard.string(forKey: interfacePreference))
    }

    static func speechLocale(selection: String?, interfaceLanguage: AppLanguage) -> Locale {
        (selection.flatMap(AppLanguage.init(rawValue:)) ?? interfaceLanguage).speechLocale
    }

    static var speechLocale: Locale {
        speechLocale(selection: UserDefaults.standard.string(forKey: speechPreference), interfaceLanguage: interfaceLanguage)
    }

    static var language: AppLanguage { replyLanguage ?? interfaceLanguage }
    static var locale: Locale { language.locale }

    static func text(_ resource: LocalizedStringResource, language: AppLanguage = language) -> String {
        var resource = resource
        resource.locale = language.locale
        return String(localized: resource)
    }

    static func identityName(_ savedName: String?) -> String {
        if let savedName, !savedName.isEmpty { return savedName }
        return text("agentbaby")
    }

    /// Use only with app-owned keys in bundled fixtures or stable diagnostic labels.
    static func catalogText(_ key: String) -> String {
        text(LocalizedStringResource(String.LocalizationValue(stringLiteral: key)))
    }

    static func decimal(_ input: String) -> Decimal? {
        let trimmed = input.folding(options: [.widthInsensitive], locale: locale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^(?:[0-9]+|[0-9]*[.,][0-9]+)$"#, options: .regularExpression) != nil else { return nil }
        let alternateSeparator = locale.decimalSeparator == "," ? "." : ","
        let grouped = #"^[0-9]{1,3}"# + NSRegularExpression.escapedPattern(for: alternateSeparator) + #"[0-9]{3}$"#
        // The numeric keyboard follows iOS. Accept its decimal key unless it could be grouping.
        guard trimmed.range(of: grouped, options: .regularExpression) == nil else { return nil }
        return Decimal(string: trimmed.replacingOccurrences(of: ",", with: "."),
                       locale: Locale(identifier: "en_US_POSIX"))
    }

    static func number(_ value: Decimal, grouping: Bool = true) -> String {
        value.formatted(.number.grouping(grouping ? .automatic : .never).locale(locale))
    }

    static func date(_ value: Date, _ style: Date.FormatStyle = .dateTime.year().month().day().hour().minute()) -> String {
        value.formatted(style.locale(locale))
    }
}
