import Foundation

struct PipTurn {
    let fallback: ChatLine
    let replacingDraft: UUID?
    let request: PipRequest
    let hasImmediateAnswer: Bool

    @MainActor
    init(message: String, store: CareStore) {
        let note = message.lowercased()
        var replacing: UUID?
        var topic: PipLookup?
        var pending: [CareEntry]?
        let text: String
        if PipLookup.concernsHealth(note) {
            topic = .careTeam
            text = Self.answer(.careTeam, store: store)
        } else if note.contains("?") || note.contains(/^(what|when|how|can|should|did|is|has|was|tell me|show me)\b/) {
            topic = Self.knownQuestion(note)
            text = topic.map { Self.answer($0, store: store) } ?? String(localized: "You can ask about my latest care or tell me what happened.")
        } else if note.contains(/^(actually|correction|change (?:it|the amount))\b/),
                  let previous = store.chat.last(where: { $0.pendingEntries != nil }),
                  var entries = previous.pendingEntries,
                  let correction = CareParser.drafts(from: note)?.first, let amount = correction.amount,
                  entries.filter({ $0.kind == .bottle }).count == 1,
                  let index = entries.firstIndex(where: { $0.kind == .bottle }) {
            entries[index].amount = amount
            entries[index].unit = correction.unit
            pending = entries
            replacing = previous.id
            text = String(localized: "I updated the draft to \(amount.formatted()) \(correction.unit.rawValue).")
        } else if note.contains(/^(actually|correction|make that|change (?:it|the amount))\b/),
                  var entry = store.lastChatEntry, !store.chat.contains(where: { $0.pendingEntries != nil }),
                  let detail = CareParser.drafts(from: entry.kind.rawValue + " " + note)?.first,
                  detail.amount != nil || detail.diaper != .unspecified || detail.milk != nil || detail.side != nil {
            if let amount = detail.amount { entry.amount = amount; entry.unit = detail.unit }
            if let milk = detail.milk { entry.milk = milk }
            if let side = detail.side { entry.side = side }
            if detail.diaper != .unspecified { entry.diaper = detail.diaper }
            pending = [entry]
            text = String(localized: "Review the correction to your saved entry.")
        } else if let entries = CareParser.drafts(from: message) {
            pending = entries
            let summary: LocalizedStringResource = entries.count == 1
                ? "I’ve drafted a \(entries[0].kind.label) entry. Review it when you’re ready to save."
                : "I’ve drafted \(entries.count) care entries. You can review and save them together."
            text = String(localized: summary)
        } else if ["hi", "hello", "hey"].contains(note) {
            text = String(localized: "Hi! What would you like to ask or log?")
        } else {
            text = String(localized: "What would you like help with? You can ask about the last feed or tell me what happened.")
        }
        fallback = ChatLine(caregiver: false, text: text, addEntry: store.entries.isEmpty && (note.contains("last") || note.contains("latest")), pendingEntries: pending)
        replacingDraft = replacing
        let prior = store.chat.suffix(6).map { PipRequest.Turn(role: $0.caregiver ? .caregiver : .pip, text: String($0.text.prefix(240))) }
        hasImmediateAnswer = topic != nil || pending != nil
        request = PipRequest(conversation: prior + [.init(role: .caregiver, text: String(message.prefix(1200)))], availableLookups: PipLookup.candidates(for: note, hint: topic), draftSummary: pending == nil ? nil : text)
    }

    @MainActor
    func resolve(_ reply: PipReply, store: CareStore) -> String {
        // Edits and grouped proposals already carry a validated, reviewable payload.
        if fallback.pendingEntries != nil {
            guard case .message(let invitation) = reply, invitation.lowercased().contains("review"),
                  !invitation.contains(where: \.isNumber),
                  !invitation.lowercased().contains(/\b(saved|logged|recorded|scheduled|confirmed)\b/) else { return fallback.text }
            return replacingDraft == nil ? invitation : fallback.text + " " + invitation
        }
        switch reply {
        case .lookup(let topic): return request.availableLookups.contains(topic) ? Self.answer(topic, store: store) : fallback.text
        case .message(let text): return text.isEmpty || hasImmediateAnswer ? fallback.text : text
        }
    }

    private static func knownQuestion(_ note: String) -> PipLookup? {
        if note.contains("next 30 minutes") { return .upcomingCheckIns }
        if note.contains("what should i do now") || note.contains("what next") { return .nextStep }
        if note.contains(/\bname\b/), !note.contains("nickname") { return .babyName }
        if note.contains("routine") || note.contains("remember") { return .routine }
        guard note.contains("last") || note.contains("latest") else { return nil }
        if note.contains("bottle") { return .latestBottle }
        if note.contains("nursing") { return .latestNursing }
        if note.contains("diaper") { return .latestDiaper }
        if note.contains("nap") { return .latestNap }
        if note.contains("feed") || note.contains("milk") { return .latestFeed }
        return .latestEvent
    }

    @MainActor
    private static func answer(_ topic: PipLookup, store: CareStore) -> String {
        let kinds: [CareKind]
        switch topic {
        case .upcomingCheckIns:
            let now = Date.now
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
        guard let entry = store.entries.filter({ kinds.contains($0.kind) }).max(by: { $0.date < $1.date }) else {
            return String(localized: "There’s no matching entry in History yet.")
        }
        if let amount = entry.amount {
            return String(localized: "Last matching entry: \(entry.kind.label), \(amount.formatted()) \(entry.unit.rawValue), \(entry.date, format: .dateTime.month().day().hour().minute()).")
        }
        return String(localized: "Last matching entry: \(entry.kind.label), \(entry.date, format: .dateTime.month().day().hour().minute()).")
    }
}

private extension PipLookup {
    static func concernsHealth(_ note: String) -> Bool {
        note.contains(/\b(fever|symptoms?|diagnos\w*|dos(age|es?)|medic(ine|ation|al)|rash|vomit\w*|injur\w*|choking|breathing|emergency)\b/)
    }

    static func candidates(for message: String, hint: Self?) -> [Self] {
        let note = message.lowercased()
        if concernsHealth(note) { return [.careTeam] }
        if let hint { return [hint] }
        var candidates: [Self] = []
        if note.contains(/\b(eat|ate|eaten|meal|milk|drink|drank|fed|feed|feeding)\b/) { candidates.append(.latestFeed) }
        if note.contains(/\bbottles?\b/) { candidates.append(.latestBottle) }
        if note.contains(/\b(nursed|nursing|breastfed)\b/) { candidates.append(.latestNursing) }
        if note.contains(/\b(diapers?|nappy|nappies)\b/) { candidates.append(.latestDiaper) }
        if note.contains(/\b(sleep|slept|nap|naps)\b/) { candidates.append(.latestNap) }
        if note.contains(/\b(check[ -]?ins?|schedule|calendar|upcoming)\b/) { candidates.append(.upcomingCheckIns) }
        if note.contains(/\b(plan|next step)\b/) { candidates.append(.nextStep) }
        return candidates
    }
}
