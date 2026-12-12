import Foundation

enum PipConversation {
    enum Failure: Error { case unsupportedWrite }

    static var turnFailure: String { String(localized: "I couldn’t complete that request. Try again or use Manual entry.") }

    @MainActor
    static func finish(_ result: PipReply, in store: CareStore, line: ChatLine, replyID: UUID) throws {
        try Task.checkCancellation()
        let outcome = try interpret(result, store: store, submitted: line.text, previous: store.lastChatEntry, now: line.date)
        if let message = outcome.message {
            try store.updateReply(replyID, text: message, agentAction: result.actionName)
        } else {
            try store.save(outcome.entries, replacingReply: replyID, agentAction: result.actionName)
        }
    }

    @MainActor
    static func fail(in store: CareStore, replyID: UUID) throws {
        try store.updateReply(replyID, text: turnFailure, agentAction: "turn", outcome: .failed)
    }

    @MainActor
    static func interpret(_ result: PipReply, store: CareStore, submitted: String, previous: CareEntry?,
                          now: Date, lookupEntries: [CareEntry]? = nil) throws -> (entries: [CareEntry], message: String?) {
        if let span = HealthDiagnostics.turn {
            return try span.measure(.validation, classify: { _ in .init(kind: .invalidInput) }) {
                try validatedOutcome(result, store: store, submitted: submitted, previous: previous, now: now, lookupEntries: lookupEntries)
            }
        }
        return try validatedOutcome(result, store: store, submitted: submitted, previous: previous, now: now, lookupEntries: lookupEntries)
    }

    @MainActor
    private static func validatedOutcome(_ result: PipReply, store: CareStore, submitted: String, previous: CareEntry?,
                                         now: Date, lookupEntries: [CareEntry]?) throws -> (entries: [CareEntry], message: String?) {
        let invalidWrite = Failure.unsupportedWrite
        switch result {
        case .message(let text), .clarification(let text):
            return ([], text)
        case .lookup(let topic):
            return ([], answer(topic, store: store, entries: lookupEntries, now: now))
        case .log(let details):
            guard permitsCareWrite(submitted) else { throw invalidWrite }
            let supported = details.count == 1 ? details : details.filter { $0.hasEvidence(in: submitted) }
            let entries = supported.compactMap { $0.validatedEntry(in: submitted, now: now) }
            guard !entries.isEmpty, entries.count == supported.count else { throw invalidWrite }
            return (entries, nil)
        case .correct(let detail):
            guard permitsCareWrite(submitted), let previous,
                  let entry = detail.validatedEntry(in: submitted, correcting: previous, now: now) else { throw invalidWrite }
            return ([entry], nil)
        }
    }

    // Reject clear contradictions at the write boundary. The provider still chooses every action.
    private static func permitsCareWrite(_ submitted: String) -> Bool {
        let text = submitted.trimmingCharacters(in: .whitespacesAndNewlines)
        let readOnlyQuestion = text.contains(#/(?i)^\s*(?:what|when|where|why|how|who)\b|^\s*(?:can|could|would)\s+you\s+(?:tell|show|explain|help)\b/#)
        let deniedEvent = text.contains(#/(?i)\b(?:did|do|does|has|have|had)\s+not\b|\b(?:didn|don|doesn|hasn|haven|hadn)['’]t\b|\b(?:never|none)\b/#)
        return !readOnlyQuestion && !deniedEvent
    }

    @MainActor
    static func answer(_ topic: PipLookup, store: CareStore, entries: [CareEntry]? = nil, now: Date = .now) -> String {
        let kinds: [CareKind]
        switch topic {
        case .upcomingCheckIns:
            let upcoming = store.checkIns.filter { (now...now.addingTimeInterval(1800)).contains($0.due) }
            guard !upcoming.isEmpty else { return String(localized: "I have no check-ins scheduled for the next 30 minutes.") }
            let list = upcoming.map { String(localized: "\($0.title) at \($0.due, format: .dateTime.hour().minute())") }.joined(separator: " · ")
            return String(localized: "Here’s what’s coming up for me: \(list).")
        case .nextStep:
            if store.napStart != nil { return String(localized: "My nap timer is running. You can finish it when I wake up.") }
            if let routine = store.routine { return String(localized: "Here’s the routine you saved for me: \(routine)") }
            return String(localized: "Would you like to check my last feed, nap, or diaper change?")
        case .babyName:
            if let name = store.profile.name, !name.isEmpty { return String(localized: "My name is \(name).") }
            return String(localized: "There’s no name saved in the profile yet.")
        case .routine:
            if let routine = store.routine { return String(localized: "Your saved routine is: \(routine)") }
            return String(localized: "There’s no saved routine yet.")
        case .careTeam: return String(localized: "Your care team can help with that medical question.")
        case .latestFeed: kinds = [.bottle, .nursing]
        case .latestBottle: kinds = [.bottle]
        case .latestNursing: kinds = [.nursing]
        case .latestDiaper: kinds = [.diaper]
        case .latestNap: kinds = [.nap]
        case .latestEvent: kinds = CareKind.allCases
        }
        guard let entry = (entries ?? store.entries).filter({ kinds.contains($0.kind) }).max(by: { $0.date < $1.date }) else {
            return String(localized: "I don’t see an entry for that in my History yet.")
        }
        let dateFormat = Date.FormatStyle.dateTime.month().day().hour().minute()
        switch entry.kind {
        case .bottle:
            if let amount = entry.amount {
                return String(localized: "My last logged bottle was \(amount.formatted()) \(entry.unit.rawValue) on \(entry.date, format: dateFormat).")
            }
            return String(localized: "My last logged bottle was \(entry.date, format: dateFormat).")
        case .nursing:
            return String(localized: "My last logged nursing session was \(entry.date, format: dateFormat).")
        case .diaper:
            return String(localized: "My last logged diaper entry was \(entry.date, format: dateFormat).")
        case .nap:
            return String(localized: "My last logged nap was \(entry.date, format: dateFormat).")
        }
    }
}
