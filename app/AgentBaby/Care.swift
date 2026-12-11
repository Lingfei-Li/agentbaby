import Foundation
import Observation

struct ChatLine: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    let caregiver: Bool
    var text: String
    var offer: CareKind?
    var resolved: Bool?
    var addEntry: Bool?
    var suggestionID: UUID?
    var pendingEntries: [CareEntry]?
}

enum CareKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case bottle, nursing, diaper, nap
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .nursing: "Nursing"
        case .bottle: "Bottle"
        case .diaper: "Diaper"
        case .nap: "Nap"
        }
    }
    var icon: String {
        switch self {
        case .nursing: "heart"
        case .bottle: "drop.fill"
        case .diaper: "checkmark"
        case .nap: "moon.fill"
        }
    }
}

enum BottleUnit: String, CaseIterable, Codable, Identifiable, Sendable {
    case ml = "mL"
    case oz = "fl oz"
    var id: Self { self }
}

struct CareEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: CareKind
    var date = Date()
    var milk: String?
    var side: String?
    var amountOffered: Decimal?
    var offeredUnit: BottleUnit?
    var notes: String?
    var nursingMinutes: Int?
    var amount: Decimal?
    var unit = BottleUnit.ml
    var diaper = Diaper.unspecified
    var end: Date?
    var isSample: Bool?
    var sleepLabel: String?

    enum Diaper: String, CaseIterable, Codable, Identifiable, Sendable {
        case unspecified, wet, dirty, both, dryCheck
        var id: Self { self }
        var label: LocalizedStringResource {
            switch self {
            case .unspecified: "Unspecified"
            case .wet: "Wet"
            case .dirty: "Dirty"
            case .both: "Both"
            case .dryCheck: "Dry check"
            }
        }
    }
}

enum CareParser {
    static func drafts(from text: String, now: Date = .now) -> [CareEntry]? {
        guard !text.contains("?") else { return nil }
        let normalized = text.lowercased()
        let clauses = normalized.replacingOccurrences(
            of: #"\s+(?:and then|and|then)\s+(?=(?:[^,;\n]*\b(?:bottle|nursing|nursed|breastfeeding|diaper|nappy|nap|sleep|ml|oz)\b))|[;\n]+"#,
            with: "\n", options: .regularExpression
        ).split(separator: "\n")
        guard !clauses.isEmpty else { return nil }
        let entries = clauses.compactMap { clause -> CareEntry? in
            guard var entry = draft(from: String(clause)) else { return nil }
            entry.date = now
            if let relative = clause.firstMatch(of: /\b(\d{1,3})\s+(minutes?|hours?)\s+ago\b/),
               let amount = Double(relative.1) {
                let secondsPerUnit = relative.2.hasPrefix("hour") ? 3600.0 : 60.0
                entry.date = now.addingTimeInterval(-amount * secondsPerUnit)
            }
            if let time = clause.firstMatch(of: /\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*([ap]m)\b/),
               let hour = Int(time.1), (1...12).contains(hour) {
                let minute = time.2.flatMap { Int($0) } ?? 0
                if minute < 60 {
                    let calendar = Calendar.current
                    let day = clause.contains("yesterday") ? calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
                    entry.date = calendar.date(bySettingHour: hour % 12 + (time.3 == "pm" ? 12 : 0), minute: minute, second: 0, of: day) ?? now
                }
            }
            return entry
        }
        return entries.count == clauses.count ? entries : nil
    }

    private static func draft(from text: String) -> CareEntry? {
        if text.contains(/\b(diaper|nappy)\b/) {
            var entry = CareEntry(kind: .diaper)
            if text.contains(/\b(dry|clean)\b/) {
                entry.diaper = .dryCheck
            } else if text.contains(/\b(both|mixed)\b/) || (text.contains("wet") && text.contains("dirty")) {
                entry.diaper = .both
            } else if text.contains(/\bwet\b/) {
                entry.diaper = .wet
            } else if text.contains(/\bdirty\b/) {
                entry.diaper = .dirty
            }
            return entry
        }
        if text.contains(/\b(nursing|nursed|breastfeed|breastfeeding|breastfed|breast(?! milk))\b/) {
            var entry = CareEntry(kind: .nursing)
            entry.side = text.firstMatch(of: /\b(left|right)\b/).map { String($0.1) }
            entry.nursingMinutes = text.firstMatch(of: /\b(\d+)\s*(?:minutes?|mins?)\b(?!\s+ago)/).flatMap { Int($0.1) }
            return entry
        }
        let amount = text.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(ml|milliliters?|fl\s*oz|oz|ounces?)\b/)
        if amount != nil || text.contains(/\b(bottle|breast milk|expressed milk|formula)\b/) {
            var entry = CareEntry(kind: .bottle)
            if text.contains("breast milk") || text.contains("expressed milk") { entry.milk = "Breast milk" }
            if text.contains("formula") { entry.milk = "Formula" }
            if let amount {
                entry.amount = Decimal(string: amount.1.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
                entry.unit = amount.2.hasPrefix("m") ? .ml : .oz
            }
            return entry
        }
        if text.contains(/\b(nap|sleep)\b/) { return CareEntry(kind: .nap) }
        return nil
    }
}

struct BabyProfile: Codable {
    enum Unit: String, CaseIterable, Identifiable, Codable {
        case kg, lb
        var id: Self { self }
    }

    var name: String?
    var birthDate: DateComponents?
    var weight: Decimal?
    var unit = Unit.kg
}

struct HandoffSnapshot: Codable, Identifiable {
    let id: String
    let date: Date
    let author: String
    let entries: [CareEntry]
    let napStart: Date?
    let routine: String?
    let checkIns: [AgreedCheckIn]
    var isSample: Bool?
    var note: String?
}

struct AgreedCheckIn: Codable, Identifiable {
    let id: UUID
    var title: String
    var due: Date
    var isSample: Bool?
    var isUpcomingSample: Bool?

    func displayed(at now: Date, calendar: Calendar = .current) -> Self {
        guard isUpcomingSample == true, isSample == true, due < now,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return self }
        var occurrence = self
        let time = calendar.dateComponents([.hour, .minute], from: due)
        if let hour = time.hour, let minute = time.minute,
           let next = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: tomorrow) {
            occurrence.due = next
        }
        return occurrence
    }
}

struct CareReminderSuggestion: Codable, Identifiable {
    enum Decision: String, Codable { case accepted, declined }

    let id: UUID
    let title: String
    let due: Date
    let source: String
    var decision: Decision?
}

struct AgentAction: Codable, Identifiable {
    enum Trigger: String, Codable { case reactive, proactive }
    enum Outcome: String, Codable { case completed, failed }

    var id = UUID()
    var date = Date()
    let name: String
    let trigger: Trigger
    let outcome: Outcome
    let messageID: UUID?
    let replyID: UUID?
    let revision: Int?
    let recordIDs: [UUID]
}

@MainActor @Observable
final class CareStore {
    private struct State: Codable {
        var entries: [CareEntry] = []
        var checkIns: [AgreedCheckIn]?
        var reminderSuggestions: [CareReminderSuggestion]?
        var napStart: Date?
        var profile: BabyProfile?
        var routine: String?
        var chat: [ChatLine]?
        var photoFile: UUID?
        var hiddenSuggestion: String?
        var handoffs: [HandoffSnapshot]?
        var savedBottleAmount: String?
        var sampleAnchor: Date?
        var sampleTimeZone: String?
        var sampleWeek: SampleCareWeek? // Read the previously embedded fixture once during migration.
        var lastChatEntry: UUID?
        var lastChatWriter: UUID?
        var messageActions: [UUID: MessageAction]?
        var agentActions: [AgentAction]?

        mutating func appendAgentAction(_ name: String, trigger: AgentAction.Trigger = .reactive,
                                        outcome: AgentAction.Outcome = .completed, message: UUID? = nil,
                                        reply: UUID? = nil, revision: Int? = nil, records: [UUID] = []) {
            if agentActions == nil { agentActions = [] }
            agentActions?.append(AgentAction(name: name, trigger: trigger, outcome: outcome,
                                            messageID: message, replyID: reply, revision: revision, recordIDs: records))
        }
    }

    private let file: URL
    private var state = State()
    private var samplePreview: SampleCareWeek?
    private(set) var unavailable = false
    private(set) var undoIDs: Set<UUID> = []
    private(set) var undoReceiptID: UUID?

    var entries: [CareEntry] { state.entries.sorted { $0.date > $1.date } }
    var napStart: Date? { state.napStart }
    var calendarSample: SampleCareWeek? {
        guard state.entries.isEmpty, checkIns.isEmpty, handoffs.isEmpty, napStart == nil else { return nil }
        return samplePreview
    }

    func resetToSampleWeek() throws {
        let calendar = Calendar.current
        let anchor = calendar.startOfDay(for: .now)
        let week = try SampleCareWeek.load(ending: anchor, calendar: calendar)
        var next = state
        next.entries = []
        next.checkIns = []
        next.reminderSuggestions = nil
        next.handoffs = []
        next.napStart = nil
        next.lastChatEntry = nil
        next.chat = []
        next.messageActions = nil
        next.agentActions = nil
        next.lastChatWriter = nil
        next.hiddenSuggestion = nil
        next.sampleAnchor = anchor
        next.sampleTimeZone = calendar.timeZone.identifier
        next.sampleWeek = nil
        try persist(next)
        samplePreview = week
        undoIDs = []
        undoReceiptID = nil
        undoOriginals = []
    }

    var checkIns: [AgreedCheckIn] { (state.checkIns ?? []).sorted { $0.due < $1.due } }

    var pendingReminderSuggestions: [CareReminderSuggestion] {
        (state.reminderSuggestions ?? []).filter { $0.decision == nil }.sorted { $0.due < $1.due }
    }

    func proposeReminderSuggestion(title: String, due: Date, source: String) throws -> CareReminderSuggestion? {
        let suggestions = state.reminderSuggestions ?? []
        if let previous = suggestions.first(where: { $0.source == source }) {
            return previous.decision == nil ? previous : nil
        }
        let proposal = CareReminderSuggestion(id: UUID(), title: title, due: due, source: source)
        var next = state
        next.reminderSuggestions = suggestions + [proposal]
        try persist(next)
        return proposal
    }

    func resolveReminderSuggestion(_ id: UUID, decision: CareReminderSuggestion.Decision, now: Date = .now) throws -> Bool {
        guard var suggestions = state.reminderSuggestions,
              let index = suggestions.firstIndex(where: { $0.id == id && $0.decision == nil }),
              decision == .declined || suggestions[index].due > now else { return false }
        suggestions[index].decision = decision
        var next = state
        next.reminderSuggestions = suggestions
        if decision == .accepted, !checkIns.contains(where: { $0.id == id }) {
            let proposal = suggestions[index]
            next.checkIns = checkIns + [AgreedCheckIn(id: id, title: proposal.title, due: proposal.due)]
        }
        try persist(next)
        return true
    }

    func schedule(_ checkIn: AgreedCheckIn) throws {
        var next = state
        guard !checkIns.contains(where: { $0.id == checkIn.id }) else { return }
        next.checkIns = checkIns + [checkIn]
        try persist(next)
    }

    func completeCheckIn(_ id: UUID) throws {
        var next = state
        next.checkIns = checkIns.filter { $0.id != id }
        try persist(next)
    }

    var chat: [ChatLine] { state.chat ?? [] }
    private(set) var photos: [Data] = []

    func appendChat(_ lines: [ChatLine]) throws {
        var next = state
        next.chat = chat + lines
        try persist(next)
    }

    var handoffs: [HandoffSnapshot] { state.handoffs ?? [] }
    var savedBottleAmount: String? { state.savedBottleAmount }

    func saveAmountTemplate(_ label: String) throws {
        var next = state
        next.savedBottleAmount = label
        try persist(next)
    }

    var lastChatEntry: CareEntry? { entries.first { $0.id == state.lastChatEntry } }
    private var undoOriginals: [CareEntry] = []

    func openHandoff(source: String) throws -> HandoffSnapshot {
        if let saved = handoffs.first(where: { $0.id == source }) { return saved }
        let latest = CareKind.allCases.compactMap { kind in entries.first { $0.kind == kind } }
        let snapshot = HandoffSnapshot(id: source, date: .now, author: "You", entries: latest,
                                       napStart: napStart, routine: routine, checkIns: checkIns)
        var next = state
        next.handoffs = handoffs + [snapshot]
        try persist(next)
        return snapshot
    }

    func updateReply(_ id: UUID, text: String, agentAction: String? = nil, outcome: AgentAction.Outcome = .completed) throws {
        var next = state
        guard let index = next.chat?.firstIndex(where: { $0.id == id && !$0.caregiver }) else { return }
        if let owner = state.messageActions?.first(where: { $0.value.replyID == id })?.key {
            guard next.messageActions?[owner]?.finished == false else { return }
            next.messageActions?[owner]?.finished = true
            if let agentAction {
                next.appendAgentAction(agentAction, outcome: outcome, message: owner, reply: id)
            }
        }
        next.chat?[index].text = text
        try persist(next)
    }

    func resolveOffer(_ id: UUID, reply: String) throws {
        var next = state
        guard var lines = next.chat, let index = lines.firstIndex(where: { $0.id == id }),
              lines[index].resolved != true else { return }
        lines[index].resolved = true
        lines.append(ChatLine(caregiver: true, text: reply))
        next.chat = lines
        try persist(next)
    }

    func setAppearance(name: String, photos: [Data]) throws {
        var next = state
        var updated = profile
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.profile = updated
        guard self.photos != photos else { try persist(next); return }

        let oldID = state.photoFile
        let newID = photos.isEmpty ? nil : UUID()
        if let newID {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let url = photoURL(newID)
            try encoder.encode(photos).write(to: url, options: [.atomic, .completeFileProtection])
            #if DEBUG
            DebugActivity.shared.record("Database", "Write profile photos", [
                "file": url.lastPathComponent, "photoBytes": photos.map(\.count)
            ])
            #endif
        }
        next.photoFile = newID
        do { try persist(next) }
        catch {
            if let newID { try? removeStoredPhoto(newID) }
            throw error
        }
        self.photos = photos
        if let oldID { try? removeStoredPhoto(oldID) }
    }

    private func removeStoredPhoto(_ id: UUID) throws {
        let url = photoURL(id)
        try FileManager.default.removeItem(at: url)
        #if DEBUG
        DebugActivity.shared.record("Database", "Remove profile photos", ["file": url.lastPathComponent])
        #endif
    }

    private func photoURL(_ id: UUID) -> URL {
        file.deletingLastPathComponent().appending(path: "photos-" + id.uuidString + ".plist")
    }

    var profile: BabyProfile { state.profile ?? BabyProfile() }
    var showProfilePrompt: Bool {
        profile.birthDate == nil || (profile.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var hiddenSuggestion: String? { state.hiddenSuggestion }

    func dismissSuggestion(_ key: String) throws {
        var next = state
        next.hiddenSuggestion = key
        try persist(next)
    }

    func saveProfile(_ profile: BabyProfile) throws {
        var next = state
        next.profile = profile
        try persist(next)
    }

    var routine: String? { state.routine }

    func setRoutine(_ text: String) throws {
        var next = state
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        next.routine = value.isEmpty ? nil : value
        try persist(next)
    }

    init(storageDirectory: URL? = nil) {
        var directoryName = "LocalCare"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            directoryName = "LocalCareTests"
        }
        #endif
        file = (storageDirectory ?? URL.applicationSupportDirectory.appending(path: directoryName)).appending(path: "records.json")
        do {
            var directory = file.deletingLastPathComponent()
            #if DEBUG
            if directoryName == "LocalCareTests",
               ProcessInfo.processInfo.environment["RESET_CARE_TEST_DATA"] == "1",
               FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
            #endif
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            if FileManager.default.fileExists(atPath: file.path) {
                state = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
                if let id = state.photoFile {
                    photos = (try? PropertyListDecoder().decode([Data].self, from: Data(contentsOf: photoURL(id)))) ?? []
                }
            }
            #if DEBUG
            if directoryName == "LocalCareTests", self.photos.isEmpty,
               ProcessInfo.processInfo.environment["USE_INSPECTOR_TEST_PHOTO"] == "1",
               let fixture = Bundle.main.url(forResource: "home-clear", withExtension: "gif") {
                try setAppearance(name: profile.name ?? "", photos: [Data(contentsOf: fixture)])
            }
            #endif
            // UI tests can explicitly request a blank care store.
            let env = ProcessInfo.processInfo.environment
            let blankFixture = directoryName == "LocalCareTests" && env["RESET_CARE_TEST_DATA"] == "1" && env["USE_SAMPLE_WEEK"] != "1"
            var calendar = Calendar.current
            if let identifier = state.sampleTimeZone, let zone = TimeZone(identifier: identifier) { calendar.timeZone = zone }
            let legacyDate = state.sampleWeek?.entries.map(\.date).max()
            let anchor = state.sampleAnchor ?? calendar.startOfDay(for: legacyDate ?? .now)
            if state.sampleAnchor != nil || state.sampleWeek != nil || !blankFixture,
               let samples = try? SampleCareWeek.load(ending: anchor, calendar: calendar) {
                if state.sampleAnchor == nil || state.sampleWeek != nil {
                    var next = state
                    next.sampleAnchor = anchor
                    next.sampleTimeZone = calendar.timeZone.identifier
                    next.sampleWeek = nil
                    try persist(next)
                }
                samplePreview = samples
            }
        } catch {
            unavailable = true
        }
    }

    func save(_ entries: [CareEntry], finishingNap: Bool = false, fromMessage id: UUID? = nil,
              replacingReply: UUID? = nil, agentAction: String? = nil) throws {
        var next = state
        // A consumed chat proposal cannot be replayed after editing or Undo.
        if let id, chat.first(where: { $0.id == id })?.pendingEntries == nil { return }
        let existing = Set(next.entries.map(\.id))
        let saved = entries.filter { !existing.contains($0.id) }
        var originals: [CareEntry] = []
        if id != nil || replacingReply != nil, let target = state.lastChatEntry,
           let replacement = entries.first(where: { $0.id == target }),
           let index = next.entries.firstIndex(where: { $0.id == target }) {
            originals.append(next.entries[index])
            next.entries[index] = replacement
        }
        next.entries.append(contentsOf: saved)
        if let replacingReply, let owner = state.messageActions?.first(where: { $0.value.replyID == replacingReply })?.key {
            // A reply may finish only once. Re-delivery must not duplicate its records.
            guard next.messageActions?[owner]?.finished == false else { return }
            next.messageActions?[owner]?.changes = (saved + originals).compactMap { touched in
                guard let after = next.entries.first(where: { $0.id == touched.id }) else { return nil }
                return EntryChange(before: originals.first(where: { $0.id == touched.id }), after: after)
            }
            next.messageActions?[owner]?.finished = true
            next.lastChatWriter = owner
            if let agentAction {
                next.appendAgentAction(agentAction, message: owner, reply: replacingReply,
                                       records: (saved + originals).map(\.id))
            }
        }
        if replacingReply != nil {
            next.lastChatEntry = entries.count == 1 ? entries.first?.id : nil
        }
        if !saved.isEmpty || !originals.isEmpty {
            let receipt: LocalizedStringResource = !originals.isEmpty ? "Entry updated." :
                (saved.count == 1 ? "Entry saved." : "\(saved.count) entries saved.")
            if let replacingReply, let index = next.chat?.firstIndex(where: { $0.id == replacingReply }) {
                next.chat?[index].text = String(localized: receipt)
            } else {
                next.chat = chat + [ChatLine(caregiver: false, text: String(localized: receipt))]
            }
        }
        if let id, let index = next.chat?.firstIndex(where: { $0.id == id }) {
            next.chat?[index].pendingEntries = nil
            next.lastChatWriter = nil
            next.lastChatEntry = entries.count == 1 ? entries.first?.id : nil
        }
        if finishingNap { next.napStart = nil }
        try persist(next)
        undoReceiptID = replacingReply ?? next.chat?.last?.id
        undoOriginals = originals
        undoIDs = Set((saved + originals).map(\.id))
    }

    func startNap() throws {
        guard state.napStart == nil else { return }
        var next = state
        next.napStart = Date()
        try persist(next)
    }

    private func messageAction(for receipt: UUID) -> (key: UUID, value: MessageAction)? {
        state.messageActions?.first { $0.value.replyID == receipt }
    }

    func canUndo(receipt: UUID) -> Bool {
        if let action = messageAction(for: receipt)?.value {
            return action.undone != true && !action.changes.isEmpty && action.changes.allSatisfy { change in
                state.entries.contains(change.after)
            }
        }
        return receipt == undoReceiptID && !undoIDs.isEmpty
    }

    func undo(receipt: UUID? = nil) throws {
        guard let receipt = receipt ?? undoReceiptID, canUndo(receipt: receipt) else { return }
        var next = state
        var restored = undoOriginals
        var removed = undoIDs
        if let (owner, action) = messageAction(for: receipt) {
            restored = action.changes.compactMap(\.before)
            removed = Set(action.changes.map { $0.after.id })
            next.messageActions?[owner]?.undone = true
            if next.lastChatWriter == owner {
                next.lastChatWriter = action.priorWriter
                next.lastChatEntry = action.prior?.id
            }
        }
        next.entries.removeAll { removed.contains($0.id) }
        next.entries.append(contentsOf: restored)
        next.chat = chat + [ChatLine(caregiver: true, text: String(localized: "Undo that.")),
                            ChatLine(caregiver: false, text: String(localized: restored.isEmpty ? "Last log removed." : "Correction undone."))]
        try persist(next)
        if receipt == undoReceiptID {
            undoIDs = []
            undoReceiptID = nil
            undoOriginals = []
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func resetSimulatorData() throws {
        let directory = file.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
            DebugActivity.shared.record("Database", "Remove care store", ["store": directory.lastPathComponent])
        }
    }
    #endif

    private struct EntryChange: Codable {
        let before: CareEntry?
        let after: CareEntry
    }

    private struct MessageAction: Codable {
        let replyID: UUID
        let prior: CareEntry?
        let priorWriter: UUID?
        var changes: [EntryChange] = []
        var finished = false
        var undone: Bool?
        var revision = 0
    }

    struct MessageEdit {
        fileprivate let id: UUID
        fileprivate let revision: Int
        fileprivate let finished: Bool
        let replyID: UUID
        let submittedAt: Date
        let previousEntry: CareEntry?
        let entries: [CareEntry]
    }

    enum EditFailure: LocalizedError {
        case changed
        var errorDescription: String? {
            String(localized: "This message’s record changed later. Edit the latest message or update the record in Timeline.")
        }
    }

    func beginMessage(_ line: ChatLine, reply: ChatLine) throws {
        guard line.caregiver, !reply.caregiver, line.id != reply.id,
              !chat.contains(where: { $0.id == line.id || $0.id == reply.id }) else { throw EditFailure.changed }
        var next = state
        next.chat = chat + [line, reply]
        var actions = next.messageActions ?? [:]
        actions[line.id] = MessageAction(replyID: reply.id, prior: lastChatEntry, priorWriter: state.lastChatWriter)
        next.messageActions = actions
        try persist(next)
    }

    func recordProactiveAgentAction(_ name: String, outcome: AgentAction.Outcome, recordIDs: [UUID] = []) throws {
        var next = state
        next.appendAgentAction(name, trigger: .proactive, outcome: outcome, records: recordIDs)
        try persist(next)
    }

    func canEditMessage(_ id: UUID) -> Bool { state.messageActions?[id].map { $0.undone != true } ?? false }
    func wasMessageEdited(_ id: UUID) -> Bool { (state.messageActions?[id]?.revision ?? 0) > 0 }

    func prepareEdit(_ id: UUID) throws -> MessageEdit {
        guard let action = state.messageActions?[id], action.undone != true, let line = chat.first(where: { $0.id == id && $0.caregiver })
        else { throw EditFailure.changed }
        var restored = state.entries
        for change in action.changes {
            guard let index = restored.firstIndex(where: { $0.id == change.after.id }), restored[index] == change.after
            else { throw EditFailure.changed }
            if let before = change.before { restored[index] = before } else { restored.remove(at: index) }
        }
        return MessageEdit(id: id, revision: action.revision, finished: action.finished, replyID: action.replyID, submittedAt: line.date,
                           previousEntry: action.prior, entries: restored.sorted { $0.date > $1.date })
    }

    /// Validate again after inference, then replace records, text, receipt and journal in one atomic write.
    func commitEdit(_ edit: MessageEdit, text: String, entries: [CareEntry], reply: String?, agentAction: String? = nil) throws {
        let fresh = try prepareEdit(edit.id)
        guard fresh.revision == edit.revision, fresh.finished == edit.finished, var action = state.messageActions?[edit.id],
              let lineIndex = chat.firstIndex(where: { $0.id == edit.id }),
              let replyIndex = chat.firstIndex(where: { $0.id == edit.replyID }),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !entries.isEmpty || reply != nil else { throw EditFailure.changed }
        var next = state
        next.entries = fresh.entries
        var inserted = action.changes.filter { $0.before == nil }.map(\.after)
        var changes: [EntryChange] = []
        for var entry in entries {
            if entry.id == action.prior?.id {
                guard entries.count == 1, let index = next.entries.firstIndex(where: { $0.id == entry.id }),
                      next.entries[index] == action.prior else { throw EditFailure.changed }
                changes.append(EntryChange(before: next.entries[index], after: entry))
                next.entries[index] = entry
            } else {
                // Preserve an existing event ID when a revised log still describes that kind of care.
                if let slot = inserted.firstIndex(where: { $0.kind == entry.kind }) {
                    entry.id = inserted.remove(at: slot).id
                }
                guard !next.entries.contains(where: { $0.id == entry.id }) else { throw EditFailure.changed }
                next.entries.append(entry)
                changes.append(EntryChange(before: nil, after: entry))
            }
        }
        let stillHasPriorTarget = next.lastChatWriter == action.priorWriter && next.lastChatEntry == action.prior?.id
        if next.lastChatWriter == edit.id || stillHasPriorTarget {
            if changes.isEmpty {
                if next.lastChatWriter == edit.id {
                    next.lastChatWriter = action.priorWriter
                    next.lastChatEntry = action.prior?.id
                }
            } else {
                next.lastChatWriter = edit.id
                next.lastChatEntry = changes.count == 1 ? changes.first?.after.id : nil
            }
        }
        let oldIDs = Set(action.changes.map { $0.after.id })
        let receipt: LocalizedStringResource = changes.contains { $0.before != nil } ? "Entry updated." :
            (changes.count == 1 ? "Entry saved." : "\(changes.count) entries saved.")
        next.chat?[lineIndex].text = text
        next.chat?[replyIndex].text = reply ?? String(localized: receipt)
        action.revision += 1
        action.finished = true
        action.changes = changes
        next.messageActions?[edit.id] = action
        if let agentAction {
            next.appendAgentAction(agentAction, message: edit.id, reply: edit.replyID,
                                   revision: action.revision, records: changes.map { $0.after.id })
        }
        try persist(next)
        if !changes.isEmpty || !undoIDs.isDisjoint(with: oldIDs) {
            undoReceiptID = edit.replyID
            undoIDs = Set(changes.map { $0.after.id })
            undoOriginals = changes.compactMap(\.before)
        }
    }

    private func persist(_ next: State) throws {
        guard !unavailable else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(next)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #if DEBUG
        let old = (try? JSONEncoder().encode(state)).flatMap {
            (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
        } ?? [:]
        let new = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let keys = Set(old.keys).union(new.keys)
        let changes = keys.reduce(into: [String: Any]()) { result, key in
            if !NSArray(array: [old[key] ?? NSNull()]).isEqual(to: [new[key] ?? NSNull()]) {
                result[key] = new[key] ?? NSNull()
            }
        }
        DebugActivity.shared.record("Database", "Write care ledger", [
            "file": file.lastPathComponent, "bytes": data.count, "changes": changes
        ])
        #endif
        state = next
    }
}

#if DEBUG
extension CareStore {
    private func persistedStateForInspection() throws -> State {
        do {
            return try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile && !unavailable {
            return State()
        }
    }

    func inspectLedger() throws -> [InspectorCollection] {
        let saved = try persistedStateForInspection()
        let care = saved.entries.sorted { $0.date > $1.date }.map(InspectorRecord.init(care:))
        let chat = (saved.chat ?? []).map { line in
            InspectorRecord(line.caregiver ? "Caregiver" : "Pip", date: line.date, value: line)
        }
        let messageDates = Dictionary((saved.chat ?? []).map { ($0.id, $0.date) }, uniquingKeysWith: { first, _ in first })
        let journal = saved.agentActions ?? []
        let recorded = Set(journal.compactMap(\.messageID))
        let legacy = (saved.messageActions ?? [:]).sorted { $0.key.uuidString < $1.key.uuidString }.compactMap { id, action in
            if recorded.contains(id) { return nil as InspectorRecord? }
            return InspectorRecord("Legacy action history", subtitle: id.uuidString, date: messageDates[id], value: action)
        }
        let actions = journal.map {
            InspectorRecord("Agent action", subtitle: $0.name, date: $0.date, value: $0)
        } + legacy
        let reminders = (saved.checkIns ?? []).map(InspectorRecord.init(reminder:))
        let handoffs = (saved.handoffs ?? []).map(InspectorRecord.init(handoff:))
        let links = [
            saved.lastChatEntry.map { InspectorRecord("Last chat entry", value: $0) },
            saved.lastChatWriter.map { InspectorRecord("Last chat writer", value: $0) },
            saved.hiddenSuggestion.map { InspectorRecord("Dismissed suggestion", value: $0) },
            saved.photoFile.map { InspectorRecord("Photo file ID", value: $0) }
        ].compactMap { $0 }

        var collections = [
            InspectorCollection("Care events", records: care),
            InspectorCollection("Conversation", records: chat),
            InspectorCollection("Agent actions", records: actions),
            InspectorCollection("Reminders", records: reminders),
            InspectorCollection("Active nap", records: saved.napStart.map {
                [InspectorRecord("Nap started", date: $0, value: $0)]
            } ?? []),
            InspectorCollection("Handoffs", records: handoffs),
            InspectorCollection("Baby profile", records: saved.profile.map {
                [InspectorRecord("Profile", value: $0)]
            } ?? []),
            InspectorCollection("Approved routine", records: saved.routine.map {
                [InspectorRecord("Routine", value: $0)]
            } ?? []),
            InspectorCollection("Saved bottle amount", records: saved.savedBottleAmount.map {
                [InspectorRecord("Bottle amount", value: $0)]
            } ?? []),
            InspectorCollection("Record links and state", records: links),
            InspectorCollection("Reminder suggestions", records: (saved.reminderSuggestions ?? []).map {
                InspectorRecord("Reminder suggestion", subtitle: $0.title, date: $0.due, value: $0)
            })
        ]
        if let week = calendarSample {
            collections.insert(sampleCollection(week, title: "Sample week"), at: 0)
        }
        return collections
    }

    func inspectStoredFiles() throws -> [InspectorFile] {
        try InspectorFile.list(in: file.deletingLastPathComponent())
    }

    func inspectSampleFile() throws -> InspectorCollection {
        try sampleCollection(samplePreview ?? SampleCareWeek.load(), title: "Sample data")
    }

    private func sampleCollection(_ week: SampleCareWeek, title: LocalizedStringResource) -> InspectorCollection {
        let records = week.entries.map(InspectorRecord.init(care:))
            + week.checkIns.map(InspectorRecord.init(reminder:))
            + week.handoffs.map(InspectorRecord.init(handoff:))
        return InspectorCollection(title, records: records)
    }

    func inspectPhotos(_ archive: InspectorFile) throws -> InspectorCollection {
        guard archive.isPhotoArchive,
              archive.url.deletingLastPathComponent().standardizedFileURL
                == file.deletingLastPathComponent().standardizedFileURL else {
            throw CocoaError(.fileReadUnknown)
        }
        let values = try archive.url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileReadUnknown)
        }
        let data = try Data(contentsOf: archive.url)
        let photos = try PropertyListDecoder().decode([Data].self, from: data)
        return InspectorCollection("Profile photos", records: photos.enumerated().reversed().map { index, data in
            InspectorRecord(photoNumber: index + 1, data: data)
        })
    }
}
#endif
