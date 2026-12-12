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
    var language = AppLocalization.language
}

enum PipLookup: String, CaseIterable, Encodable, Sendable {
    case latestFeed, latestBottle, latestNursing, latestDiaper, latestNap, latestEvent
    case upcomingCheckIns, nextStep, babyName, routine, careTeam
}

enum PipReply: Encodable, Sendable {
    case lookup(PipLookup)
    case message(String)
    case clarification(String)
    case log([PipCareDetails])
    case correct(PipCareDetails)

    var actionName: String {
        switch self {
        case .message: "message"
        case .clarification: "clarify"
        case .lookup(let lookup): lookup.rawValue
        case .log(let entries):
            entries.count == 1 ? "log" + entries[0].kind.rawValue.capitalized : "logMultiple"
        case .correct: "correct"
        }
    }
}

struct PipCareDetails: Codable, Equatable, Sendable {
    let kind: CareKind
    let amount: Decimal?
    let unit: BottleUnit?
    let diaper: CareEntry.Diaper?
    let minutesAgo: Int?
    let milk: String?
    let side: String?
    let nursingMinutes: Int?

    func hasEvidence(in text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }
        let values = [kind.rawValue, diaper?.rawValue, milk, side].compactMap { $0?.lowercased() }
        return values.contains(where: { words.contains(Substring($0)) })
    }

    func validatedEntry(in submitted: String, correcting prior: CareEntry? = nil,
                        now: Date = .now) -> CareEntry? {
        let words = submitted.lowercased().split { !$0.isLetter }
        let normalized = submitted.folding(options: [.widthInsensitive], locale: nil)
        let explicitNumbers = Set(normalized.matches(of: #/[-−]?\d+(?:[.,]\d+)?/#).compactMap { match in
            Decimal(string: String(match.0).replacingOccurrences(of: ",", with: "."),
                    locale: Locale(identifier: "en_US_POSIX"))
        })
        guard prior == nil || prior?.kind == kind,
              amount.map({ $0 > 0 && kind == .bottle && unit != nil && explicitNumbers.contains($0) }) ?? true,
              diaper.map({ _ in kind == .diaper }) ?? true,
              minutesAgo.map({ (0...10_080).contains($0) }) ?? true,
              nursingMinutes.map({ $0 > 0 && kind == .nursing }) ?? true,
              side.map({ kind == .nursing && ["left", "right"].contains($0) &&
                         (words.contains(Substring($0)) || LocalizedCareInput.language(of: submitted) != nil) }) ?? true,
              milk.map({ kind == .bottle && ["Formula", "Breast milk"].contains($0) }) ?? true,
              prior != nil || kind != .bottle || amount != nil || milk != nil
        else { return nil }
        var entry = prior ?? CareEntry(kind: kind, date: now)
        if let amount, let unit { entry.amount = amount; entry.unit = unit }
        if let diaper { entry.diaper = diaper }
        if let minutesAgo {
            entry.date = now.addingTimeInterval(-Double(minutesAgo) * 60)
            if kind == .nap, LocalizedCareInput.language(of: submitted) != nil { entry.end = now }
        }
        if let milk { entry.milk = milk; entry.milkIsCustom = nil }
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


#if DEBUG && targetEnvironment(simulator)
actor ObservabilityTestModel: PipReplyProvider {
    func reply(to request: PipRequest) async throws -> PipReply {
        try await Task.sleep(for: .seconds(1))
        return .log([PipCareDetails(kind: .diaper, amount: nil, unit: nil, diaper: .wet, minutesAgo: nil,
                                   milk: nil, side: nil, nursingMinutes: nil)])
    }
}

#endif
