import Foundation

enum PipConversation {
    enum Failure: Error { case unsupportedWrite }

    static var guidanceUnavailable: String { AppLocalization.text("Care guidance is currently unavailable.") }

    /// The current build has no approved waiver. Only app-authored tracking replies may reach Chat.
    static func trackingText(for line: ChatLine) -> String? {
        if line.caregiver { return line.text }
        if line.suggestionID != nil { return nil }
        if line.verifiedTrackingReply == true { return line.text }
        if let offer = line.offer {
            let text: LocalizedStringResource = offer == .bottle
                ? "I spotted a bottle. Did I just have a feed?"
                : "I spotted a diaper. Did I just have a change?"
            return AppLanguage.allCases.contains(where: { AppLocalization.text(text, language: $0) == line.text })
                ? line.text : AppLocalization.text(text)
        }
        // V1 rows are unclassified. Preserve only known app-authored receipts and status text.
        let knownTrackingText: [LocalizedStringResource] = [
            "Entry saved.", "Entry updated.", "Last log removed.", "Correction undone.",
            "Nap timer started.", "Check-in completed.", "Routine saved.", "Routine removed."
        ]
        if AppLanguage.allCases.contains(where: { language in
            knownTrackingText.contains(where: { AppLocalization.text($0, language: language) == line.text })
                || AppLocalization.text("I couldn’t complete that request. Try again or use Manual entry.", language: language) == line.text
        }) {
            return line.text
        }
        return nil
    }

    static func trackingContext(_ lines: [ChatLine]) -> [PipRequest.Turn] {
        lines.compactMap { line in
            guard let text = trackingText(for: line), !text.isEmpty else { return nil }
            return PipRequest.Turn(role: line.caregiver ? .caregiver : .pip, text: String(text.prefix(240)))
        }
    }

    static var turnFailure: String { AppLocalization.text("I couldn’t complete that request. Try again or use Manual entry.") }

    @MainActor
    static func finish(_ result: PipReply, in store: CareStore, line: ChatLine, replyID: UUID) throws {
        try Task.checkCancellation()
        let outcome = try interpret(result, store: store, submitted: line.text, previous: store.lastChatEntry, now: line.date)
        if let message = outcome.message {
            try store.updateReply(replyID, text: message, agentAction: result.actionName, verifiedTrackingReply: true)
        } else {
            try store.save(outcome.entries, replacingReply: replyID, agentAction: result.actionName)
        }
    }

    @MainActor
    static func fail(in store: CareStore, replyID: UUID) throws {
        try store.updateReply(replyID, text: turnFailure, agentAction: "turn", outcome: .failed, verifiedTrackingReply: true)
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
        // A mixed request still gets the confirmed fact. Guidance requests never authorize care writes.
        if let message = localTrackingResponse(to: submitted, store: store, entries: lookupEntries, now: now) {
            return ([], message)
        }
        let invalidWrite = Failure.unsupportedWrite
        let localized = LocalizedCareInput.language(of: submitted) != nil
            ? LocalizedCareInput.reply(to: submitted, previous: previous?.kind)
            : nil
        switch result {
        case .message:
            return ([], trackingMessage(for: submitted))
        case .clarification:
            return ([], trackingQuestion(for: submitted, previous: previous))
        case .lookup(let topic):
            return ([], answer(topic, store: store, entries: lookupEntries, now: now))
        case .log(let details):
            guard permitsCareWrite(submitted) else { throw invalidWrite }
            if let localized {
                guard case .log(let expected) = localized, expected == details else { throw invalidWrite }
            }
            let supported = details.count == 1 || localized != nil ? details : details.filter { $0.hasEvidence(in: submitted) }
            let entries = supported.compactMap { $0.validatedEntry(in: submitted, now: now) }
            guard !entries.isEmpty, entries.count == supported.count else { throw invalidWrite }
            return (entries, nil)
        case .correct(let detail):
            if let localized {
                guard case .correct(let expected) = localized, expected == detail else { throw invalidWrite }
            }
            guard permitsCareWrite(submitted), let previous,
                  let entry = detail.validatedEntry(in: submitted, correcting: previous, now: now) else { throw invalidWrite }
            return ([entry], nil)
        }
    }

    @MainActor
    static func localTrackingResponse(to submitted: String, store: CareStore, entries: [CareEntry]? = nil,
                                      now: Date) -> String? {
        if let help = appTrackingHelp(for: submitted) { return help }
        if let message = LocalizedCareInput.trackingHelp(submitted) {
            switch message {
            case .greeting: return AppLocalization.text("Hi there! What would you like to log or look up?")
            case .identity: return AppLocalization.text("I’m Pip. I help you track my care.")
            case .capabilities: return AppLocalization.text("I can help you keep track of my feeds, diapers, and naps.")
            case .logging: return AppLocalization.text("Type what happened, or tap + and choose Manual entry.")
            }
        }
        guard requestsGuidance(submitted) else { return nil }
        if let factual = factualPartOfGuidanceRequest(submitted) {
            return answer(factual, store: store, entries: entries, now: now)
        }
        return guidanceUnavailable
    }

    private static func requestsGuidance(_ text: String) -> Bool {
        text.contains(#/(?i)\b(?:what|when|how much|how long)\s+should\b|\bshould\s+(?:i|we|my baby)\b|\b(?:is it time (?:to|for)|(?:do|would) (?:i|we) need to)\b|\b(?:safe sleep guide|care guidance|feeding advice|care tutorial)\b/#)
            || LocalizedCareInput.requestsGuidance(text)
            || text.contains(#/(?i)^\s*how\s+(?:do|can)\s+(?:i|we)\s+(?:feed|burp|bathe|swaddle|soothe|change|put)\b/#)
    }

    private static func factualPartOfGuidanceRequest(_ text: String) -> PipLookup? {
        if text.contains(#/(?i)\bnext\s+30\s+minutes\b/#) { return .upcomingCheckIns }
        guard let fact = text.firstMatch(of: #/(?i)\blast\s+(bottle|feed|nursing|nap|diaper|entry)\b/#) else { return nil }
        switch fact.1.lowercased() {
        case "bottle": return .latestBottle
        case "feed": return .latestFeed
        case "nursing": return .latestNursing
        case "nap": return .latestNap
        case "diaper": return .latestDiaper
        default: return .latestEvent
        }
    }

    private static func appTrackingHelp(for submitted: String) -> String? {
        if submitted.contains(#/(?i)^\s*who (?:are you|is pip)[?!. ]*$/#) {
            return AppLocalization.text("I’m Pip. I help you track my care.")
        }
        if submitted.contains(#/(?i)^\s*how (?:do|can|should) (?:i|we) (?:log|record|enter)\b/#) {
            return AppLocalization.text("Type what happened, or tap + and choose Manual entry.")
        }
        return nil
    }

    private static func trackingMessage(for submitted: String) -> String {
        if submitted.contains(#/(?i)^\s*(?:what can you do|what do you do)\s*[?!.]?\s*$/#) {
            return AppLocalization.text("I can help you keep track of my feeds, diapers, and naps.")
        }
        if submitted.contains(#/(?i)^\s*(?:hello|hi|hey)(?:[, ]+pip)?[!.?]?\s*$/#) {
            return AppLocalization.text("Hi there! What would you like to log or look up?")
        }
        if submitted.contains(#/(?i)\b(?:saved|logged|recorded|scheduled)\b/#) {
            return AppLocalization.text("You can check my Timeline for that entry.")
        }
        return guidanceUnavailable
    }

    private static func trackingQuestion(for submitted: String, previous: CareEntry?) -> String {
        let topic = LocalizedCareInput.topic(in: submitted)
        if topic == .diaper || submitted.contains(#/(?i)\b(?:changed|diaper|nappy)\b/#) {
            return AppLocalization.text("Was my diaper wet, dirty, both, or did you check it without changing it?")
        }
        if topic == .bottle || submitted.contains(#/(?i)\b(?:bottle|formula)\b/#) {
            return AppLocalization.text("How much did I drink, and was it in mL or fl oz?")
        }
        if topic == .nursing || submitted.contains(#/(?i)\b(?:nursing|breastfed|breastfeeding)\b/#) {
            return AppLocalization.text("When did I nurse?")
        }
        if submitted.contains(#/(?i)\b(?:feed|fed|feeding)\b/#) {
            return AppLocalization.text("Was my feed a bottle or nursing?")
        }
        if topic == .nap || submitted.contains(#/(?i)\b(?:nap|slept|sleep)\b/#) {
            return AppLocalization.text("When did I sleep?")
        }
        if previous != nil && submitted.contains(#/(?i)\b(?:correction|actually|change that)\b/#) {
            return AppLocalization.text("What should I change in my last entry?")
        }
        return AppLocalization.text("What would you like to log for me?")
    }

    // Reject clear contradictions at the write boundary. The provider still chooses every action.
    private static func permitsCareWrite(_ submitted: String) -> Bool {
        let text = submitted.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitRecordRequest = text.contains(#/(?i)^(?:can|could|would)\s+you\s+(?:please\s+)?(?:log|record|add|save|correct|update)\b/#)
        let startsAsQuestion = text.contains(#/(?i)^(?:what|when|where|why|how|who|which)\b|^(?:am|is|are|was|were|did|do|does|can|could|would|have|has|had|should|will|may|might)\s+(?:i|you|we|he|she|they|it|my|our|the|baby|pip)\b/#)
        let readOnlyQuestion = !explicitRecordRequest && (startsAsQuestion || LocalizedCareInput.isReadOnly(text))
        let deniedEvent = text.contains(#/(?i)\b(?:did|do|does|has|have|had)\s+not\b|\b(?:didn|don|doesn|hasn|haven|hadn)['’]t\b|\b(?:never|none)\b/#)
        let plan = text.contains(#/(?i)\b(?:will|going to|plan to|intend to|might|maybe)\s+(?:give|use|feed|change|nurse|log|record|put|nap|sleep)\b/#)
        return !readOnlyQuestion && !deniedEvent && !plan && !LocalizedCareInput.deniesEvent(text)
    }

    @MainActor
    static func answer(_ topic: PipLookup, store: CareStore, entries: [CareEntry]? = nil, now: Date = .now) -> String {
        let kinds: [CareKind]
        switch topic {
        case .upcomingCheckIns:
            let upcoming = store.checkIns.filter { (now...now.addingTimeInterval(1800)).contains($0.due) }
            guard !upcoming.isEmpty else { return AppLocalization.text("I have no check-ins scheduled for the next 30 minutes.") }
            let list = upcoming.map { AppLocalization.text("\($0.displayTitle) at \($0.due, format: .dateTime.hour().minute().locale(AppLocalization.locale))") }.joined(separator: " · ")
            return AppLocalization.text("Here’s what’s coming up for me: \(list).")
        case .nextStep:
            if store.napStart != nil { return AppLocalization.text("My nap timer is running.") }
            return guidanceUnavailable
        case .babyName:
            if let name = store.profile.name, !name.isEmpty { return AppLocalization.text("My name is \(name).") }
            return AppLocalization.text("There’s no name saved in the profile yet.")
        case .routine:
            if let routine = store.routine { return AppLocalization.text("Your saved routine is: \(routine)") }
            return AppLocalization.text("There’s no saved routine yet.")
        case .careTeam: return AppLocalization.text("Your care team can help with that medical question.")
        case .latestFeed: kinds = [.bottle, .nursing]
        case .latestBottle: kinds = [.bottle]
        case .latestNursing: kinds = [.nursing]
        case .latestDiaper: kinds = [.diaper]
        case .latestNap: kinds = [.nap]
        case .latestEvent: kinds = CareKind.allCases
        }
        guard let entry = (entries ?? store.entries).filter({ kinds.contains($0.kind) }).max(by: { $0.date < $1.date }) else {
            return AppLocalization.text("I don’t see an entry for that in my History yet.")
        }
        let dateFormat = Date.FormatStyle.dateTime.month().day().hour().minute().locale(AppLocalization.locale)
        switch entry.kind {
        case .bottle:
            if let amount = entry.amount {
                return AppLocalization.text("My last logged bottle was \(AppLocalization.number(amount)) \(entry.unit.rawValue) on \(entry.date, format: dateFormat).")
            }
            return AppLocalization.text("My last logged bottle was \(entry.date, format: dateFormat).")
        case .nursing:
            return AppLocalization.text("My last logged nursing session was \(entry.date, format: dateFormat).")
        case .diaper:
            return AppLocalization.text("My last logged diaper entry was \(entry.date, format: dateFormat).")
        case .nap:
            return AppLocalization.text("My last logged nap was \(entry.date, format: dateFormat).")
        }
    }
}
