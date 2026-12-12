import Foundation

enum PipConversation {
    enum Failure: Error { case unsupportedWrite }

    static var guidanceUnavailable: String { String(localized: "Care guidance is currently unavailable.") }

    /// The current build has no approved waiver. Only app-authored tracking replies may reach Chat.
    static func trackingText(for line: ChatLine) -> String? {
        if line.caregiver { return line.text }
        if line.suggestionID != nil { return nil }
        if line.verifiedTrackingReply == true { return line.text }
        if let offer = line.offer {
            return offer == .bottle
                ? String(localized: "I spotted a bottle. Did I just have a feed?")
                : String(localized: "I spotted a diaper. Did I just have a change?")
        }
        // V1 rows are unclassified. Preserve only known app-authored receipts and status text.
        let knownTrackingText: [LocalizedStringResource] = [
            "Entry saved.", "Entry updated.", "Last log removed.", "Correction undone.",
            "Nap timer started.", "Check-in completed.", "Routine saved.", "Routine removed."
        ]
        if knownTrackingText.contains(where: { String(localized: $0) == line.text }) || line.text == turnFailure {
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

    static var turnFailure: String { String(localized: "I couldn’t complete that request. Try again or use Manual entry.") }

    @MainActor
    static func finish(_ result: PipReply, in store: CareStore, line: ChatLine, replyID: UUID) throws {
        try Task.checkCancellation()
        if requestsGuidance(line.text),
           let message = localTrackingResponse(to: line.text, store: store, now: line.date) {
            try store.updateReply(replyID, text: message, agentAction: result.actionName, verifiedTrackingReply: true)
            return
        }
        if case .reminder(let command) = result {
            let previousRequest = PipReminderCommand.isTimingReply(line.text) ? store.pendingReminderRequest(before: line.id) : nil
            guard let title = command.validatedTitle(in: line.text)
                ?? previousRequest.flatMap({ command.validatedTitle(in: $0) }) else { throw Failure.unsupportedWrite }
            guard let due = command.validatedDue(in: line.text, after: line.date), due > .now else {
                try store.updateReply(replyID, text: PipClarification.reminderTime.question, agentAction: "clarify",
                                      verifiedTrackingReply: true, awaitingReminderTime: previousRequest == nil)
                return
            }
            let reminder = AgreedCheckIn(id: line.id, title: title, due: due)
            let timeFormat = Date.FormatStyle.dateTime.month().day().hour().minute()
            let receipt = String(localized: "Reminder saved in Timeline. \(title) at \(due, format: timeFormat).")
            try store.commitChatReminder(reminder, replyID: replyID, receipt: receipt)
            return
        }
        if case .toolClarification(.reminderTime) = result, PipReminderCommand.requestsCreation(in: line.text) {
            try store.updateReply(replyID, text: PipClarification.reminderTime.question, agentAction: "clarify",
                                  verifiedTrackingReply: true, awaitingReminderTime: true)
            return
        }
        let previous: CareEntry?
        if case .correct = result {
            previous = try store.correctionTarget(for: replyID)
            if previous == nil {
                try store.updateReply(replyID, text: PipClarification.correction.question, agentAction: "clarify",
                                      verifiedTrackingReply: true)
                return
            }
        } else {
            previous = store.lastChatEntry
        }
        let outcome = try interpret(result, store: store, submitted: line.text, previous: previous, now: line.date)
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
        // A mixed request still gets the confirmed fact. Guidance requests never authorize care writes.
        if requestsGuidance(submitted),
           let message = localTrackingResponse(to: submitted, store: store, entries: lookupEntries, now: now) {
            return ([], message)
        }
        let invalidWrite = Failure.unsupportedWrite
        switch result {
        case .message:
            return ([], appTrackingHelp(for: submitted) ?? trackingMessage(for: submitted))
        case .toolMessage(let response):
            return ([], response.text)
        case .clarification:
            return ([], trackingQuestion(for: submitted, previous: previous))
        case .toolClarification(let clarification):
            return ([], clarification.question)
        case .lookup(let topic):
            return ([], answer(topic, store: store, entries: lookupEntries, now: now))
        case .appHelp(let topic):
            return ([], PipAppHelp.local(topic).text)
        case .reminder:
            throw invalidWrite
        case .log(let details):
            guard permitsCareWrite(submitted) else { throw invalidWrite }
            if explicitlyCorrectsPrevious(submitted) { return ([], PipClarification.correction.question) }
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

    @MainActor
    static func localTrackingResponse(to submitted: String, store: CareStore, entries: [CareEntry]? = nil,
                                      now: Date) -> String? {
        if let help = appTrackingHelp(for: submitted) { return help }
        guard requestsGuidance(submitted) else { return nil }
        if let factual = factualPartOfGuidanceRequest(submitted) {
            return answer(factual, store: store, entries: entries, now: now)
        }
        return guidanceUnavailable
    }

    private static func requestsGuidance(_ text: String) -> Bool {
        text.contains(#/(?i)\b(?:what|when|how much|how long)\s+should\b|\bshould\s+(?:i|we|my baby)\b|\b(?:is it time (?:to|for)|(?:do|would) (?:i|we) need to)\b|\b(?:safe sleep guide|care guidance|feeding advice|care tutorial)\b/#)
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
            return String(localized: "I’m Pip. I help you track my care.")
        }
        if submitted.contains(#/(?i)^\s*how (?:do|can|should) (?:i|we) (?:log|record|enter)\b/#) {
            return String(localized: "Type what happened, or tap + and choose Manual entry.")
        }
        return nil
    }

    private static func trackingMessage(for submitted: String) -> String {
        if submitted.contains(#/(?i)^\s*(?:what can you do|what do you do)\s*[?!.]?\s*$/#) {
            return String(localized: "I can help you keep track of my feeds, diapers, and naps.")
        }
        if submitted.contains(#/(?i)^\s*(?:hello|hi|hey)(?:[, ]+pip)?[!.?]?\s*$/#) {
            return String(localized: "Hi there! What would you like to log or look up?")
        }
        if submitted.contains(#/(?i)\b(?:saved|logged|recorded|scheduled)\b/#) {
            return String(localized: "You can check my Timeline for that entry.")
        }
        return guidanceUnavailable
    }

    private static func trackingQuestion(for submitted: String, previous: CareEntry?) -> String {
        if submitted.contains(#/(?i)\b(?:changed|diaper|nappy)\b/#) {
            return String(localized: "Was my diaper wet, dirty, both, or did you check it without changing it?")
        }
        if submitted.contains(#/(?i)\b(?:bottle|formula)\b/#) {
            return String(localized: "How much did I drink, and was it in mL or fl oz?")
        }
        if submitted.contains(#/(?i)\b(?:nursing|breastfed|breastfeeding)\b/#) {
            return String(localized: "When did I nurse?")
        }
        if submitted.contains(#/(?i)\b(?:feed|fed|feeding)\b/#) {
            return String(localized: "Was my feed a bottle or nursing?")
        }
        if submitted.contains(#/(?i)\b(?:nap|slept|sleep)\b/#) {
            return String(localized: "When did I sleep?")
        }
        if previous != nil && submitted.contains(#/(?i)\b(?:correction|actually|change that)\b/#) {
            return String(localized: "What should I change in my last entry?")
        }
        return String(localized: "What would you like to log for me?")
    }

    // Reject clear contradictions at the write boundary. The provider still chooses every action.
    private static func explicitlyCorrectsPrevious(_ submitted: String) -> Bool {
        submitted.contains(#/(?i)\b(?:correct|change|update|edit|make|move|adjust)\s+(?:(?:my|the)\s+)?(?:last|previous|earlier|that|it)\b|\bi\s+meant\s+(?:(?:my|the)\s+)?(?:last|previous|earlier)\b/#)
    }

    private static func permitsCareWrite(_ submitted: String) -> Bool {
        let text = submitted.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitRecordRequest = text.contains(#/(?i)^(?:can|could|would)\s+you\s+(?:please\s+)?(?:log|record|add|save|correct|update)\b/#)
        let startsAsQuestion = text.contains(#/(?i)^(?:what|when|where|why|how|who|which)\b|^(?:am|is|are|was|were|did|do|does|can|could|would|have|has|had|should|will|may|might)\s+(?:i|you|we|he|she|they|it|my|our|the|baby|pip)\b/#)
        let readOnlyQuestion = !explicitRecordRequest && (startsAsQuestion || text.hasSuffix("?"))
        let deniedEvent = text.contains(#/(?i)\b(?:did|do|does|has|have|had)\s+not\b|\b(?:didn|don|doesn|hasn|haven|hadn)['’]t\b|\b(?:never|none)\b/#)
        let futureCare = text.contains(#/(?i)\b(?:will|going to|plan to|about to)\s+(?:give|feed|nurse|change|start|put)\b/#)
        let hypothetical = text.contains(#/(?i)^\s*(?:if|suppose|hypothetically)\b|\bi\s+wonder\s+if\b/#)
        return !readOnlyQuestion && !deniedEvent && !futureCare && !hypothetical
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
            if store.napStart != nil { return String(localized: "My nap timer is running.") }
            return guidanceUnavailable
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
