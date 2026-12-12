import Foundation

/// Only conversation data crosses this boundary. The provider cannot mutate care state.
protocol PipReplyProvider: Sendable {
    func reply(to request: PipRequest) async throws -> PipReply
}

struct PipRequest: Encodable, Sendable {
    struct Turn: Encodable, Sendable {
        enum Role: String, Encodable, Sendable { case caregiver, pip }
        let role: Role
        let text: String
    }
    let conversation: [Turn]
    let lastEntryKind: CareKind?
    var composerSelections: [String] = []
    var pendingReminderRequest: String?
}

enum PipLookup: String, CaseIterable, Codable, Sendable {
    case latestFeed, latestBottle, latestNursing, latestDiaper, latestNap, latestEvent
    case upcomingCheckIns, nextStep, babyName, routine, careTeam
}

enum PipClarification: String, CaseIterable, Codable, Sendable {
    case feedKind, amount, time, diaper, correction, reminderTitle, reminderTime, general

    var question: String {
        switch self {
        case .feedKind: String(localized: "Was my feed a bottle, nursing, or both?")
        case .amount: String(localized: "How much did I drink, and was it in mL or fl oz?")
        case .time: String(localized: "When did that happen?")
        case .diaper: String(localized: "Was my diaper wet, dirty, both, or did you check it without changing it?")
        case .correction: String(localized: "Which entry should I change, and what should I update?")
        case .reminderTitle: String(localized: "What should I remind you about?")
        case .reminderTime: String(localized: "When should I remind you?")
        case .general: String(localized: "What would you like me to do?")
        }
    }
}

enum PipChatResponse: String, CaseIterable, Codable, Sendable {
    case greeting, thanks, capability, identity, guidanceUnavailable, unsupported

    var text: String {
        switch self {
        case .greeting: String(localized: "Hi there! What would you like to log or look up?")
        case .thanks: String(localized: "You’re welcome.")
        case .capability: String(localized: "I can help you track my feeds, diapers, and naps, look them up, and set reminders.")
        case .identity: String(localized: "I’m Pip. I help you track my care.")
        case .guidanceUnavailable: PipConversation.guidanceUnavailable
        case .unsupported: String(localized: "I couldn’t find a way to do that here. I can log or look up my care and set reminders.")
        }
    }
}

enum PipReply: Encodable, Sendable {
    case lookup(PipLookup)
    case message(String)
    case toolMessage(PipChatResponse)
    case clarification(String)
    case toolClarification(PipClarification)
    case log([PipCareDetails])
    case correct(PipCareDetails)
    case reminder(PipReminderCommand)
    case appHelp(PipAppHelp.Topic)

    var actionName: String {
        switch self {
        case .message, .toolMessage: "message"
        case .clarification, .toolClarification: "clarify"
        case .lookup(let lookup): lookup.rawValue
        case .log(let entries):
            entries.count == 1 ? "log" + entries[0].kind.rawValue.capitalized : "logMultiple"
        case .correct: "correct"
        case .reminder: "createReminder"
        case .appHelp: "appHelp"
        }
    }
}

struct PipCareDetails: Codable, Sendable {
    let kind: CareKind
    let amount: Decimal?
    let unit: BottleUnit?
    let diaper: CareEntry.Diaper?
    let minutesAgo: Int?
    let milk: String?
    let side: String?
    let nursingMinutes: Int?
    let amountOffered: Decimal?
    let offeredUnit: BottleUnit?

    init(kind: CareKind, amount: Decimal?, unit: BottleUnit?, diaper: CareEntry.Diaper?, minutesAgo: Int?,
         milk: String?, side: String?, nursingMinutes: Int?, amountOffered: Decimal? = nil, offeredUnit: BottleUnit? = nil) {
        self.kind = kind
        self.amount = amount
        self.unit = unit
        self.diaper = diaper
        self.minutesAgo = minutesAgo
        self.milk = milk
        self.side = side
        self.nursingMinutes = nursingMinutes
        self.amountOffered = amountOffered
        self.offeredUnit = offeredUnit
    }

    func hasEvidence(in text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }
        let values = [kind.rawValue, diaper?.rawValue, milk, side].compactMap { $0?.lowercased() }
        return values.contains(where: { words.contains(Substring($0)) })
    }

    func validatedEntry(in submitted: String, correcting prior: CareEntry? = nil,
                        now: Date = .now) -> CareEntry? {
        let words = submitted.lowercased().split { !$0.isLetter }
        let explicitNumbers = Set(submitted.matches(of: #/[-−]?\d+(?:[.,]\d+)?/#).compactMap { match in
            Decimal(string: String(match.0).replacingOccurrences(of: ",", with: "."),
                    locale: Locale(identifier: "en_US_POSIX"))
        })
        func values(_ quantities: [Substring]) -> Set<Decimal> {
            Set(quantities.compactMap {
                Decimal(string: String($0).replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
            })
        }
        let consumed = values(submitted.matches(of: #/(?i)\b(?:drank|took|finished|consumed)\s+(?:(?:only|just|a|an)\s+)*(\d+(?:[.,]\d+)?)\b/#).map(\.1))
        var offered = values(submitted.matches(of: #/(?i)\boffered\s+(?:(?:her|him|them|the baby|a|an)\s+)?(\d+(?:[.,]\d+)?)\b/#).map(\.1))
        if !consumed.isEmpty {
            offered.formUnion(values(submitted.matches(of: #/(?i)\b(?:poured|prepared)\s+(?:(?:her|him|them|the baby|a|an)\s+)?(\d+(?:[.,]\d+)?)\b/#).map(\.1)))
            offered.formUnion(values(submitted.matches(of: #/(?i)\bput\s+(\d+(?:[.,]\d+)?)\s*(?:ml|fl\s+oz|oz)\s+(?:in|into)\s+(?:a|the)\s+bottle\b/#).map(\.1)))
        }
        let finishedAll = submitted.contains(#/(?i)\b(?:drank|took|finished|consumed)\s+(?:it all|all(?: of it)?)\b/#)
        let refused = submitted.contains(#/(?i)\b(?:drank|took|consumed)\s+(?:none|nothing|zero)\b/#)
        let reportsBottle = words.contains("bottle") && submitted.contains(#/(?i)\b(?:had|took|drank|finished|gave|fed)\b/#)
        let explicitOffsets = Set(submitted.matches(of: #/(?i)\b(\d{1,4})\s*(min(?:ute)?s?|hr?s?|hours?)\s+ago\b/#)
            .compactMap { match in Int(match.1).map { $0 * (match.2.lowercased().hasPrefix("h") ? 60 : 1) } })
        let explicitDurations = Set(submitted.matches(of: #/(?i)\b(\d{1,4})\s*(min(?:ute)?s?)\b(?!\s+ago\b)/#)
            .compactMap { Int($0.1) })
        let volumes = submitted.matches(of: #/(?i)\b(\d+(?:[.,]\d+)?)\s*(ml|millilit(?:er|re)s?|(?:fl\.?\s*|fluid\s+)?(?:oz|ounces?))\b/#)
            .compactMap { match -> (Decimal, BottleUnit)? in
                guard let value = values([match.1]).first else { return nil }
                return (value, match.2.lowercased().hasPrefix("m") ? .ml : .oz)
            }
        func supports(unit: BottleUnit?, amount: Decimal, previous: BottleUnit?) -> Bool {
            guard let unit else { return false }
            let attached = Set(volumes.filter { $0.0 == amount }.map(\.1))
            if !attached.isEmpty { return attached == Set([unit]) }
            let allUnits = Set(volumes.map(\.1))
            return allUnits.isEmpty ? unit == previous : allUnits == Set([unit])
        }
        guard prior == nil || prior?.kind == kind,
              kind != .bottle || !refused,
              amount.map({ $0 > 0 && kind == .bottle && explicitNumbers.contains($0)
                  && supports(unit: unit, amount: $0, previous: prior?.unit) }) ?? true,
              amount.map({ consumed.isEmpty ? !offered.contains($0) || finishedAll : consumed.contains($0) }) ?? true,
              amountOffered.map({ $0 > 0 && kind == .bottle && offered.contains($0)
                  && supports(unit: offeredUnit, amount: $0, previous: prior?.offeredUnit) }) ?? true,
              diaper.map({ _ in kind == .diaper }) ?? true,
              minutesAgo.map({ (0...10_080).contains($0) && (explicitOffsets.contains($0)
                  || ($0 == 0 && submitted.contains(#/(?i)\b(?:right|just)\s+now\b/#))) }) ?? true,
              nursingMinutes.map({ $0 > 0 && kind == .nursing && explicitDurations.contains($0) }) ?? true,
              side.map({ kind == .nursing && ["left", "right"].contains($0) && words.contains(Substring($0)) }) ?? true,
              milk.map({ kind == .bottle && ["Formula", "Breast milk"].contains($0) }) ?? true,
              prior != nil || kind != .bottle || amount != nil || milk != nil || reportsBottle
        else { return nil }
        var entry = prior ?? CareEntry(kind: kind, date: now)
        if let amount, let unit { entry.amount = amount; entry.unit = unit }
        if let amountOffered, let offeredUnit { entry.amountOffered = amountOffered; entry.offeredUnit = offeredUnit }
        if let diaper { entry.diaper = diaper }
        if let minutesAgo { entry.date = now.addingTimeInterval(-Double(minutesAgo) * 60) }
        if let milk { entry.milk = milk }
        if let side { entry.side = side }
        if let nursingMinutes { entry.nursingMinutes = nursingMinutes }
        return entry
    }
}

#if DEBUG
struct UnavailablePipModel: PipReplyProvider {
    func reply(to request: PipRequest) async throws -> PipReply {
        throw CocoaError(.featureUnsupported)
    }
}
#endif
