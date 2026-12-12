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
    var verifiedTrackingReply: Bool?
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
    var milkIsCustom: Bool?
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

    var displayMilk: String? {
        guard let milk, milkIsCustom != true else { return milk }
        switch milk {
        case "Breast milk": return AppLocalization.text("Breast milk")
        case "Expressed milk": return AppLocalization.text("Expressed milk")
        case "Formula": return AppLocalization.text("Formula")
        default: return milk
        }
    }

    var displaySide: String? {
        switch side?.lowercased() {
        case "left": AppLocalization.text("Left")
        case "right": AppLocalization.text("Right")
        case "left then right": AppLocalization.text("Left then right")
        default: side
        }
    }

    var displaySleepLabel: String? {
        switch sleepLabel {
        case "Nap": AppLocalization.text("Nap")
        case "Night sleep": AppLocalization.text("Night sleep")
        default: sleepLabel
        }
    }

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
        if let localized = LocalizedCareInput.reply(to: text, previous: .bottle) {
            switch localized {
            case .log(let records):
                let entries = records.compactMap { $0.validatedEntry(in: text, now: now) }
                return entries.count == records.count ? entries : nil
            case .correct(let record):
                return record.validatedEntry(in: text, correcting: CareEntry(kind: .bottle, date: now), now: now).map { [$0] }
            default: return nil
            }
        }
        guard !LocalizedCareInput.isReadOnly(text), !LocalizedCareInput.deniesEvent(text) else { return nil }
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

struct BabyProfile: Codable, Equatable {
    enum Unit: String, CaseIterable, Identifiable, Codable {
        case kg, lb
        var id: Self { self }
    }

    var name: String?
    var birthDate: DateComponents?
    var weight: Decimal?
    var unit = Unit.kg
}

struct HandoffSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let date: Date
    let author: String
    let entries: [CareEntry]
    let napStart: Date?
    let routine: String?
    let checkIns: [AgreedCheckIn]
    var isSample: Bool?
    var note: String?
    var sampleNote: Bool?

    var displayNote: String? { (isSample == true || sampleNote == true) ? note.map(SampleCareCopy.note) : note }
}

struct AgreedCheckIn: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var due: Date
    var isSample: Bool?
    var isUpcomingSample: Bool?
    var sampleTitle: Bool?

    var displayTitle: String { (isSample == true || sampleTitle == true) ? SampleCareCopy.checkIn(title) : title }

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

struct CareReminderSuggestion: Codable, Identifiable, Equatable {
    enum Decision: String, Codable { case accepted, declined }

    let id: UUID
    let title: String
    let due: Date
    let source: String
    var decision: Decision?
    var sampleTitle: Bool?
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
    static let databaseFilename = CareDatabase.filename
    private static let chatPageSize = 20

    private struct Preferences: Codable, Equatable {
        var napStart: Date?
        var profile: BabyProfile?
        var routine: String?
        var sampleRoutine: Bool?
        var photoFile: UUID?
        var hiddenSuggestion: String?
        var savedBottleAmount: String?
        var sampleAnchor: Date?
        var sampleTimeZone: String?
        var lastChatEntry: UUID?
        var lastChatWriter: UUID?
        var undo: UndoReceipt?
    }

    private struct State {
        var preferences = Preferences()
        var entries: [CareEntry] = []
        var checkIns: [AgreedCheckIn] = []
        var reminderSuggestions: [CareReminderSuggestion] = []
        var handoffs: [HandoffSnapshot] = []
    }

    private struct LegacyState: Decodable {
        var entries: [CareEntry]
        var checkIns: [AgreedCheckIn]?
        var reminderSuggestions: [CareReminderSuggestion]?
        var chat: [ChatLine]?
        var handoffs: [HandoffSnapshot]?
        var sampleWeek: SampleCareWeek?
        var messageActions: [UUID: MessageAction]?
        var agentActions: [AgentAction]?
    }

    private let file: URL
    @ObservationIgnored private var database: CareDatabase?
    private var state = State()
    private var samplePreview: SampleCareWeek?
    private(set) var unavailable = false
    @ObservationIgnored private var storageFailure: Error?
    @ObservationIgnored private var readFailureTimes: [HealthDiagnostics.Stage: ContinuousClock.Instant] = [:]
    private(set) var visibleChat: [ChatLine] = []
    private(set) var hasOlderChat = false
    private(set) var lastChatLine: ChatLine?
    private var oldestChatPosition: Int64?
    private var hasLoadedOlderChat = false
    private var pendingChatReply: UUID?

    var undoIDs: Set<UUID> { Set(state.preferences.undo?.changes.map { $0.after.id } ?? []) }

    var entries: [CareEntry] { state.entries.sorted { $0.date > $1.date } }
    var napStart: Date? { state.preferences.napStart }
    var calendarSample: SampleCareWeek? {
        guard state.entries.isEmpty, checkIns.isEmpty, handoffs.isEmpty, napStart == nil else { return nil }
        return samplePreview
    }

    func resetToSampleData(now: Date = .now) throws {
        let week = try SampleCareWeek.load(ending: now)
        let cutoff = now.addingTimeInterval(-6 * 3600)
        let exchanges = SampleCareExchange.recent(relativeTo: now)
        let reminders = [
            CareReminderSuggestion(id: UUID(), title: "Restock the changing bag",
                                   due: now.addingTimeInterval(45 * 60), source: "sample-changing-bag", sampleTitle: true),
            CareReminderSuggestion(id: UUID(), title: "Pack a spare bottle",
                                   due: now.addingTimeInterval(80 * 60), source: "sample-spare-bottle", decision: .accepted, sampleTitle: true),
            CareReminderSuggestion(id: UUID(), title: "Check the spare clothes",
                                   due: now.addingTimeInterval(120 * 60), source: "sample-spare-clothes", decision: .declined, sampleTitle: true)
        ]
        var next = state
        next.entries = week.entries.filter { ($0.end ?? $0.date) <= cutoff }.map { entry in
            var entry = entry
            entry.id = UUID()
            entry.isSample = nil
            return entry
        } + exchanges.compactMap(\.entry)
        next.checkIns = week.checkIns.filter { $0.due <= cutoff }.map {
            AgreedCheckIn(id: UUID(), title: $0.title, due: $0.due, sampleTitle: true)
        } + reminders.filter { $0.decision == .accepted }.map {
            AgreedCheckIn(id: $0.id, title: $0.title, due: $0.due, sampleTitle: $0.sampleTitle)
        }
        next.reminderSuggestions = reminders
        let latestFirst = next.entries.sorted { $0.date > $1.date }
        let checkIns = next.checkIns
        func snapshot(at date: Date, author: String, note: String?) -> HandoffSnapshot {
            let latest = CareKind.allCases.compactMap { kind in
                latestFirst.first { $0.kind == kind && ($0.end ?? $0.date) <= date }
            }
            let upcoming = checkIns.filter { (0...86_400).contains($0.due.timeIntervalSince(date)) }
            return HandoffSnapshot(id: UUID().uuidString, date: date, author: author,
                                   entries: latest, napStart: nil, routine: nil, checkIns: upcoming, note: note, sampleNote: true)
        }
        next.handoffs = week.handoffs.filter { $0.date <= cutoff }.map {
            snapshot(at: $0.date, author: $0.author, note: $0.note)
        } + [snapshot(at: now.addingTimeInterval(-28 * 60), author: "Sam",
                       note: "The last bottle and diaper change are both logged.")]

        next.preferences.napStart = now.addingTimeInterval(-18 * 60)
        next.preferences.profile = next.preferences.profile ?? BabyProfile(name: "Milo")
        if next.preferences.routine == nil {
            next.preferences.routine = SampleCareCopy.routineKey
            next.preferences.sampleRoutine = true
        }
        next.preferences.savedBottleAmount = next.preferences.savedBottleAmount ?? "80 mL"
        next.preferences.hiddenSuggestion = nil
        let latestWrite = exchanges.last { $0.entry != nil }
        next.preferences.lastChatEntry = latestWrite?.entry?.id
        next.preferences.lastChatWriter = latestWrite?.message.id
        next.preferences.undo = latestWrite.flatMap { exchange in
            exchange.entry.map { UndoReceipt(id: exchange.reply.id, changes: [EntryChange(before: nil, after: $0)]) }
        }

        try persist(next, appending: exchanges.flatMap { [$0.message, $0.reply] }, clearingConversation: true) { database in
            var priorEntry: CareEntry?
            var priorWriter: UUID?
            for exchange in exchanges {
                let changes = exchange.entry.map { [EntryChange(before: nil, after: $0)] } ?? []
                let action = MessageAction(replyID: exchange.reply.id, prior: priorEntry, priorWriter: priorWriter,
                                           changes: changes, finished: true)
                try database.writeMessageAction(action, message: exchange.message.id, reply: exchange.reply.id)
                try database.appendAgentAction(AgentAction(date: exchange.reply.date, name: exchange.actionName,
                                                           trigger: .reactive, outcome: .completed,
                                                           messageID: exchange.message.id, replyID: exchange.reply.id,
                                                           revision: nil, recordIDs: changes.map { $0.after.id }))
                if let entry = exchange.entry {
                    priorEntry = entry
                    priorWriter = exchange.message.id
                }
            }
        }
    }

    var checkIns: [AgreedCheckIn] { state.checkIns.sorted { $0.due < $1.due } }

    var pendingReminderSuggestions: [CareReminderSuggestion] {
        state.reminderSuggestions.filter { $0.decision == nil }.sorted { $0.due < $1.due }
    }

    func proposeReminderSuggestion(title: String, due: Date, source: String) throws -> CareReminderSuggestion? {
        let suggestions = state.reminderSuggestions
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
        var suggestions = state.reminderSuggestions
        guard let index = suggestions.firstIndex(where: { $0.id == id && $0.decision == nil }),
              decision == .declined || suggestions[index].due > now else { return false }
        suggestions[index].decision = decision
        var next = state
        next.reminderSuggestions = suggestions
        if decision == .accepted, !checkIns.contains(where: { $0.id == id }) {
            let proposal = suggestions[index]
            next.checkIns = checkIns + [AgreedCheckIn(id: id, title: proposal.title, due: proposal.due, sampleTitle: proposal.sampleTitle)]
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

    var hasChat: Bool { lastChatLine != nil }
    private(set) var photos: [Data] = []

    func recentChat(limit: Int, before id: UUID? = nil) throws -> [ChatLine] {
        try read(.chat) { try $0.recentChat(limit: limit, before: id) }
    }

    func chatLine(_ id: UUID) -> ChatLine? { try? read(.chat) { try $0.chatLine(id) } }

    func hasUnresolvedOffer(_ kind: CareKind) throws -> Bool {
        try read(.offers) { try $0.hasUnresolvedOffer(kind) }
    }

    func loadOlderChat() throws {
        guard hasOlderChat, let oldestChatPosition else { return }
        let page = try read(.chat) {
            try $0.chatPage(limit: Self.chatPageSize, before: oldestChatPosition, including: pendingChatReply)
        }
        visibleChat.insert(contentsOf: page.lines, at: 0)
        self.oldestChatPosition = page.oldest
        hasOlderChat = page.hasOlder
        hasLoadedOlderChat = true
    }

    func appendChat(_ lines: [ChatLine]) throws {
        try persist(state, appending: lines)
    }


    var handoffs: [HandoffSnapshot] { state.handoffs }
    var savedBottleAmount: String? { state.preferences.savedBottleAmount }

    func saveAmountTemplate(_ label: String) throws {
        var next = state
        next.preferences.savedBottleAmount = label
        try persist(next)
    }

    var lastChatEntry: CareEntry? { entries.first { $0.id == state.preferences.lastChatEntry } }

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

    func updateReply(_ id: UUID, text: String, agentAction: String? = nil, outcome: AgentAction.Outcome = .completed,
                     verifiedTrackingReply: Bool = false) throws {
        guard var reply = try read(.chat, { try $0.chatLine(id) }), !reply.caregiver else { return }
        var action = try read(.editHistory) { try $0.readMessageAction(MessageAction.self, reply: id) }
        if action != nil {
            guard action?.value.finished == false else { return }
            action?.value.finished = true
        }
        reply.text = text
        reply.verifiedTrackingReply = verifiedTrackingReply
        let journal = action.flatMap { owner in
            agentAction.map { AgentAction(name: $0, trigger: .reactive, outcome: outcome,
                                          messageID: owner.key, replyID: id, revision: nil, recordIDs: []) }
        }
        try persist(state, updating: [reply], messageAction: action, journal: journal)
    }

    func resolveOffer(_ id: UUID, reply: String) throws {
        guard var line = try read(.chat, { try $0.chatLine(id) }), line.resolved != true else { return }
        line.resolved = true
        try persist(state, updating: [line], appending: [ChatLine(caregiver: true, text: reply)])
    }

    func setAppearance(name: String, photos: [Data]) throws {
        var next = state
        var updated = profile
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.preferences.profile = updated
        guard self.photos != photos else { try persist(next); return }

        let oldID = state.preferences.photoFile
        let newID = photos.isEmpty ? nil : UUID()
        if let newID {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let url = photoURL(newID)
            try HealthDiagnostics.begin(.storageWrite).measure(.photo) {
                try encoder.encode(photos).write(to: url, options: [.atomic, .completeFileProtection])
            }
            #if DEBUG
            DebugActivity.shared.record(.storage, "Write profile photos", [
                "file": url.lastPathComponent, "photoBytes": photos.prefix(16).map(\.count)
            ])
            #endif
        }
        next.preferences.photoFile = newID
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
        try HealthDiagnostics.begin(.storageWrite).measure(.photoCleanup) {
            try FileManager.default.removeItem(at: url)
        }
        #if DEBUG
        DebugActivity.shared.record(.storage, "Remove profile photos", ["file": url.lastPathComponent])
        #endif
    }

    private func photoURL(_ id: UUID) -> URL {
        file.deletingLastPathComponent().appending(path: "photos-" + id.uuidString + ".plist")
    }

    var profile: BabyProfile { state.preferences.profile ?? BabyProfile() }
    var showProfilePrompt: Bool {
        profile.birthDate == nil || (profile.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var hiddenSuggestion: String? { state.preferences.hiddenSuggestion }

    func dismissSuggestion(_ key: String) throws {
        var next = state
        next.preferences.hiddenSuggestion = key
        try persist(next)
    }

    func saveProfile(_ profile: BabyProfile) throws {
        var next = state
        next.preferences.profile = profile
        try persist(next)
    }

    var routine: String? {
        let saved = state.preferences.routine
        return state.preferences.sampleRoutine == true && saved == SampleCareCopy.routineKey ? SampleCareCopy.routine : saved
    }

    func setRoutine(_ text: String) throws {
        var next = state
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        next.preferences.routine = value.isEmpty ? nil : value
        next.preferences.sampleRoutine = nil
        try persist(next)
    }

    init(storageDirectory: URL? = nil) {
        var directoryName = "LocalCare"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            directoryName = "LocalCareTests"
        }
        #endif
        file = (storageDirectory ?? URL.applicationSupportDirectory.appending(path: directoryName))
            .appending(path: Self.databaseFilename)
        let startup = HealthDiagnostics.begin(.storageStartup)
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        do {
            var directory = file.deletingLastPathComponent()
            try startup.measure(.directory) {
                #if DEBUG
                if directoryName == "LocalCareTests",
                   ProcessInfo.processInfo.environment["RESET_CARE_TEST_DATA"] == "1",
                   FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
                #endif
                #if os(iOS)
                let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
                #else
                let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
                #endif
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: attributes)
                try FileManager.default.setAttributes(attributes, ofItemAtPath: directory.path)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
            }

            let legacyFile = directory.appending(path: "records.json")
            let database = try startup.measure(.open, classify: CareDatabase.diagnosticFailure) {
                try CareDatabase(file: file)
            }
            let imported = try startup.measure(.migration, classify: CareDatabase.diagnosticFailure) {
                try database.initialize(observing: startup) {
                    guard FileManager.default.fileExists(atPath: legacyFile.path) else { return false }
                    try startup.measure(.legacyImport, classify: CareDatabase.diagnosticFailure) {
                        try Self.importLegacy(from: legacyFile, into: database)
                    }
                    return true
                }
            }
            let (saved, page, last) = try startup.measure(.state, classify: CareDatabase.diagnosticFailure) {
                (try Self.readState(from: database), try database.chatPage(limit: Self.chatPageSize), try database.lastChatLine())
            }
            state = saved
            visibleChat = page.lines
            oldestChatPosition = page.oldest
            hasOlderChat = page.hasOlder
            lastChatLine = last
            self.database = database
            if imported, FileManager.default.fileExists(atPath: legacyFile.path) {
                try? startup.measure(.legacyCleanup) { try FileManager.default.removeItem(at: legacyFile) }
            }
            if let id = state.preferences.photoFile {
                photos = (try? startup.measure(.photo) {
                    try PropertyListDecoder().decode([Data].self, from: Data(contentsOf: photoURL(id)))
                }) ?? []
            }
            #if DEBUG
            if directoryName == "LocalCareTests", self.photos.isEmpty,
               ProcessInfo.processInfo.environment["USE_INSPECTOR_TEST_PHOTO"] == "1",
               let fixture = Bundle.main.url(forResource: "home-clear", withExtension: "gif") {
                try setAppearance(name: profile.name ?? "", photos: [Data(contentsOf: fixture)])
            }
            #endif
            let env = ProcessInfo.processInfo.environment
            let blankFixture = directoryName == "LocalCareTests" && env["RESET_CARE_TEST_DATA"] == "1" && env["USE_SAMPLE_WEEK"] != "1"
            var calendar = Calendar.current
            if let identifier = state.preferences.sampleTimeZone, let zone = TimeZone(identifier: identifier) {
                calendar.timeZone = zone
            }
            let anchor = state.preferences.sampleAnchor ?? calendar.startOfDay(for: .now)
            if state.preferences.sampleAnchor != nil || !blankFixture,
               let samples = try? startup.measure(.samples, { try SampleCareWeek.load(ending: anchor, calendar: calendar) }) {
                if state.preferences.sampleAnchor == nil {
                    var next = state
                    next.preferences.sampleAnchor = anchor
                    next.preferences.sampleTimeZone = calendar.timeZone.identifier
                    try persist(next)
                }
                samplePreview = samples
            }
            startup.record(.finished)
            #if DEBUG
            DebugActivity.shared.record(.database, "Open care ledger", ["status": "Ready", "elapsed": start.duration(to: .now).description])
            #endif
        } catch {
            storageFailure = error
            unavailable = true
            startup.record(.finished, .failed, failure: CareDatabase.diagnosticFailure(error))
            #if DEBUG
            logLedgerFailure("Open care ledger", error, since: start)
            #endif
        }
    }

    private static func importLegacy(from file: URL, into database: CareDatabase) throws {
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        let legacy = try decoder.decode(LegacyState.self, from: data)
        var preferences = try decoder.decode(Preferences.self, from: data)
        if preferences.sampleAnchor == nil, let week = legacy.sampleWeek {
            var calendar = Calendar.current
            if let identifier = preferences.sampleTimeZone, let zone = TimeZone(identifier: identifier) {
                calendar.timeZone = zone
            }
            preferences.sampleAnchor = calendar.startOfDay(for: week.entries.map(\.date).max() ?? .now)
            preferences.sampleTimeZone = calendar.timeZone.identifier
        }
        try database.writePreferences(preferences)
        try writeRecords(State(preferences: preferences, entries: legacy.entries, checkIns: legacy.checkIns ?? [],
                               reminderSuggestions: legacy.reminderSuggestions ?? [], handoffs: legacy.handoffs ?? []),
                         replacing: State(), into: database)
        for line in legacy.chat ?? [] { try database.insertChat(line) }
        for (id, action) in legacy.messageActions ?? [:] {
            try database.writeMessageAction(action, message: id, reply: action.replyID)
        }
        for action in legacy.agentActions ?? [] { try database.appendAgentAction(action) }
    }

    private nonisolated static func readState(from database: CareDatabase) throws -> State {
        try State(preferences: database.readPreferences(Preferences.self) ?? Preferences(),
                  entries: database.readRecords(CareEntry.self, from: .care),
                  checkIns: database.readRecords(AgreedCheckIn.self, from: .reminders),
                  reminderSuggestions: database.readRecords(CareReminderSuggestion.self, from: .suggestions),
                  handoffs: database.readRecords(HandoffSnapshot.self, from: .handoffs))
    }

    private static func writeRecords(_ next: State, replacing previous: State, into database: CareDatabase) throws {
        if next.entries != previous.entries {
            try database.syncRecords(next.entries, replacing: previous.entries, in: .care, id: { $0.id.uuidString }, date: \.date)
        }
        if next.checkIns != previous.checkIns {
            try database.syncRecords(next.checkIns, replacing: previous.checkIns, in: .reminders, id: { $0.id.uuidString }, date: \.due)
        }
        if next.reminderSuggestions != previous.reminderSuggestions {
            try database.syncRecords(next.reminderSuggestions, replacing: previous.reminderSuggestions, in: .suggestions,
                                     id: { $0.id.uuidString }, date: \.due)
        }
        if next.handoffs != previous.handoffs {
            try database.syncRecords(next.handoffs, replacing: previous.handoffs, in: .handoffs, id: \.id, date: \.date)
        }
    }

    private func requireDatabase() throws -> CareDatabase {
        guard !unavailable, let database else { throw storageFailure ?? CocoaError(.fileWriteUnknown) }
        return database
    }

    private func read<Value>(_ stage: HealthDiagnostics.Stage, _ work: (CareDatabase) throws -> Value) throws -> Value {
        let start = ContinuousClock.now
        do {
            return try work(requireDatabase())
        } catch {
            let failure = CareDatabase.diagnosticFailure(error)
            if let span = HealthDiagnostics.turn {
                span.record(stage, .failed, since: start, failure: failure)
            } else if readFailureTimes[stage].map({ $0.duration(to: start) >= .seconds(1) }) ?? true {
                readFailureTimes[stage] = start
                HealthDiagnostics.begin(.storageRead).record(stage, .failed, since: start, failure: failure)
            }
            throw error
        }
    }

    func save(_ entries: [CareEntry], finishingNap: Bool = false, fromMessage id: UUID? = nil,
              replacingReply: UUID? = nil, agentAction: String? = nil) throws {
        var proposal = try id.flatMap { id in try read(.chat) { try $0.chatLine(id) } }
        // A consumed chat proposal cannot be replayed after editing or Undo.
        if id != nil, proposal?.pendingEntries == nil { return }
        var action = try replacingReply.flatMap { id in
            try read(.editHistory) { try $0.readMessageAction(MessageAction.self, reply: id) }
        }
        if let action, action.value.finished { return }

        var next = state
        var existing = Set(next.entries.map(\.id))
        let saved = entries.filter { existing.insert($0.id).inserted }
        var changes = saved.map { EntryChange(before: nil, after: $0) }
        if id != nil || replacingReply != nil, let target = state.preferences.lastChatEntry,
           let replacement = entries.first(where: { $0.id == target }),
           let index = next.entries.firstIndex(where: { $0.id == target }) {
            changes.append(EntryChange(before: next.entries[index], after: replacement))
            next.entries[index] = replacement
        }
        next.entries.append(contentsOf: saved)
        if let owner = action?.key {
            action?.value.changes = changes
            action?.value.finished = true
            next.preferences.lastChatWriter = owner
        }
        if replacingReply != nil {
            next.preferences.lastChatEntry = entries.count == 1 ? entries.first?.id : nil
        }

        var updating: [ChatLine] = []
        var appending: [ChatLine] = []
        var receiptID = replacingReply
        if !changes.isEmpty {
            let receipt: LocalizedStringResource = changes.contains { $0.before != nil } ? "Entry updated." :
                (saved.count == 1 ? "Entry saved." : "\(saved.count) entries saved.")
            if let replacingReply, var reply = try read(.chat, { try $0.chatLine(replacingReply) }) {
                reply.text = AppLocalization.text(receipt)
                reply.verifiedTrackingReply = true
                if proposal?.id == reply.id { proposal = reply }
                else { updating.append(reply) }
            } else {
                let reply = ChatLine(caregiver: false, text: AppLocalization.text(receipt), verifiedTrackingReply: true)
                appending.append(reply)
                receiptID = reply.id
            }
        }
        if var proposal {
            proposal.pendingEntries = nil
            updating.append(proposal)
            next.preferences.lastChatWriter = nil
            next.preferences.lastChatEntry = entries.count == 1 ? entries.first?.id : nil
        }
        if finishingNap { next.preferences.napStart = nil }
        next.preferences.undo = receiptID.flatMap { changes.isEmpty ? nil : UndoReceipt(id: $0, changes: changes) }
        let journal = action.flatMap { owner in
            agentAction.map { AgentAction(name: $0, trigger: .reactive, outcome: .completed, messageID: owner.key,
                                          replyID: replacingReply, revision: nil, recordIDs: changes.map { $0.after.id }) }
        }
        try persist(next, updating: updating, appending: appending, messageAction: action, journal: journal)
    }

    func startNap() throws {
        guard state.preferences.napStart == nil else { return }
        var next = state
        next.preferences.napStart = Date()
        try persist(next)
    }

    private func undoChanges(receipt: UUID, messageAction: MessageAction?) -> [EntryChange]? {
        let pending = state.preferences.undo
        let changes = messageAction?.changes ?? (pending?.id == receipt ? pending?.changes : nil)
        guard messageAction?.undone != true, let changes, !changes.isEmpty,
              changes.allSatisfy({ state.entries.contains($0.after) }) else { return nil }
        return changes
    }

    func canUndo(receipt: UUID) -> Bool {
        do {
            let action = try read(.editHistory) { try $0.readMessageAction(MessageAction.self, reply: receipt) }
            return undoChanges(receipt: receipt, messageAction: action?.value) != nil
        } catch {
            return false
        }
    }

    func undo(receipt: UUID? = nil) throws {
        guard let receipt = receipt ?? state.preferences.undo?.id else { return }
        var action = try read(.editHistory) { try $0.readMessageAction(MessageAction.self, reply: receipt) }
        guard let changes = undoChanges(receipt: receipt, messageAction: action?.value) else { return }
        var next = state
        if let owner = action?.key {
            action?.value.undone = true
            if next.preferences.lastChatWriter == owner {
                next.preferences.lastChatWriter = action?.value.priorWriter
                next.preferences.lastChatEntry = action?.value.prior?.id
            }
        }
        if next.preferences.undo?.id == receipt { next.preferences.undo = nil }
        let removed = Set(changes.map { $0.after.id })
        let restored = changes.compactMap(\.before)
        next.entries.removeAll { removed.contains($0.id) }
        next.entries.append(contentsOf: restored)
        try persist(next, appending: [
            ChatLine(caregiver: true, text: AppLocalization.text("Undo that.")),
            ChatLine(caregiver: false, text: AppLocalization.text(restored.isEmpty ? "Last log removed." : "Correction undone."), verifiedTrackingReply: true)
        ], messageAction: action)
    }

    #if DEBUG && targetEnvironment(simulator)
    func resetSimulatorData() throws {
        let directory = file.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
            database = nil
            unavailable = true
            DebugActivity.shared.record(.storage, "Remove care store", ["store": directory.lastPathComponent])
        }
    }
    #endif

    private struct EntryChange: Codable, Equatable {
        let before: CareEntry?
        let after: CareEntry
    }

    private struct UndoReceipt: Codable, Equatable {
        let id: UUID
        let changes: [EntryChange]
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
            AppLocalization.text("This message’s record changed later. Edit the latest message or update the record in Timeline.")
        }
    }

    func beginMessage(_ line: ChatLine, reply: ChatLine) throws {
        guard line.caregiver, !reply.caregiver, line.id != reply.id,
              try read(.chat, { try $0.chatLine(line.id) == nil && $0.chatLine(reply.id) == nil })
        else { throw EditFailure.changed }
        let action = MessageAction(replyID: reply.id, prior: lastChatEntry, priorWriter: state.preferences.lastChatWriter)
        try persist(state, appending: [line, reply], messageAction: (line.id, action), startingReply: reply.id)
    }

    func recordProactiveAgentAction(_ name: String, outcome: AgentAction.Outcome, recordIDs: [UUID] = []) throws {
        let action = AgentAction(name: name, trigger: .proactive, outcome: outcome, messageID: nil,
                                 replyID: nil, revision: nil, recordIDs: recordIDs)
        try persist(state, journal: action)
    }

    func canEditMessage(_ id: UUID) -> Bool {
        guard let action = try? read(.editHistory, { try $0.readMessageAction(MessageAction.self, message: id) }) else { return false }
        return action.undone != true
    }

    func wasMessageEdited(_ id: UUID) -> Bool {
        let action = try? read(.editHistory, { try $0.readMessageAction(MessageAction.self, message: id) })
        return (action?.revision ?? 0) > 0
    }

    func prepareEdit(_ id: UUID) throws -> MessageEdit {
        guard let action = try read(.editHistory, { try $0.readMessageAction(MessageAction.self, message: id) }), action.undone != true,
              let line = try read(.chat, { try $0.chatLine(id) }), line.caregiver else { throw EditFailure.changed }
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
    func commitEdit(_ edit: MessageEdit, text: String, entries: [CareEntry], reply: String?, agentAction: String? = nil,
                    verifiedTrackingReply: Bool = false) throws {
        let fresh = try prepareEdit(edit.id)
        guard fresh.revision == edit.revision, fresh.finished == edit.finished,
              var action = try read(.editHistory, { try $0.readMessageAction(MessageAction.self, message: edit.id) }),
              var line = try read(.chat, { try $0.chatLine(edit.id) }),
              var receiptLine = try read(.chat, { try $0.chatLine(edit.replyID) }),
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
        let stillHasPriorTarget = next.preferences.lastChatWriter == action.priorWriter && next.preferences.lastChatEntry == action.prior?.id
        if next.preferences.lastChatWriter == edit.id || stillHasPriorTarget {
            if changes.isEmpty {
                if next.preferences.lastChatWriter == edit.id {
                    next.preferences.lastChatWriter = action.priorWriter
                    next.preferences.lastChatEntry = action.prior?.id
                }
            } else {
                next.preferences.lastChatWriter = edit.id
                next.preferences.lastChatEntry = changes.count == 1 ? changes.first?.after.id : nil
            }
        }
        let oldIDs = Set(action.changes.map { $0.after.id })
        let receipt: LocalizedStringResource = changes.contains { $0.before != nil } ? "Entry updated." :
            (changes.count == 1 ? "Entry saved." : "\(changes.count) entries saved.")
        line.text = text
        receiptLine.text = reply ?? AppLocalization.text(receipt)
        receiptLine.verifiedTrackingReply = reply == nil || verifiedTrackingReply
        action.revision += 1
        action.finished = true
        action.changes = changes
        let journal = agentAction.map {
            AgentAction(name: $0, trigger: .reactive, outcome: .completed, messageID: edit.id,
                        replyID: edit.replyID, revision: action.revision, recordIDs: changes.map { $0.after.id })
        }
        if !changes.isEmpty || !undoIDs.isDisjoint(with: oldIDs) {
            next.preferences.undo = changes.isEmpty ? nil : UndoReceipt(id: edit.replyID, changes: changes)
        }
        try persist(next, updating: [line, receiptLine], messageAction: (edit.id, action), journal: journal)
    }

    private func persist(_ next: State, updating: [ChatLine] = [], appending: [ChatLine] = [],
                         messageAction: (key: UUID, value: MessageAction)? = nil, journal: AgentAction? = nil,
                         clearingConversation: Bool = false, startingReply: UUID? = nil,
                         additionalWrites: ((CareDatabase) throws -> Void)? = nil) throws {
        let span = HealthDiagnostics.turn ?? HealthDiagnostics.begin(.storageWrite)
        let start = ContinuousClock.now
        let preferencesChanged = next.preferences != state.preferences
        let chatChanged = clearingConversation || !updating.isEmpty || !appending.isEmpty
        var pendingReply = startingReply ?? pendingChatReply
        if clearingConversation || updating.contains(where: { $0.id == pendingReply && !$0.text.isEmpty }) {
            pendingReply = nil
        }
        #if DEBUG
        let oldEntries = state.entries
        #endif
        let conversation: (CareDatabase.ChatPage, ChatLine?)?
        do {
            let database = try requireDatabase()
            conversation = try database.transaction(observing: span) {
                if clearingConversation { try database.clearConversation() }
                try Self.writeRecords(next, replacing: state, into: database)
                if preferencesChanged { try database.writePreferences(next.preferences) }
                for line in appending { try database.insertChat(line) }
                for line in updating { try database.updateChat(line) }
                if let (id, action) = messageAction {
                    try database.writeMessageAction(action, message: id, reply: action.replyID)
                }
                if let journal { try database.appendAgentAction(journal) }
                try additionalWrites?(database)
                guard chatChanged else { return nil }
                let page: CareDatabase.ChatPage
                if hasLoadedOlderChat, !clearingConversation, let oldestChatPosition {
                    page = try database.chatWindow(from: oldestChatPosition, including: pendingReply)
                } else {
                    page = try database.chatPage(limit: Self.chatPageSize, including: pendingReply)
                }
                return (page, try database.lastChatLine())
            }
        } catch {
            span.record(.write, .failed, since: start, failure: CareDatabase.diagnosticFailure(error))
            #if DEBUG
            logLedgerFailure("Write care ledger", error, since: start)
            #endif
            throw error
        }
        span.record(.write, .committed, since: start)
        let applyStart = ContinuousClock.now
        state = next
        if let (page, last) = conversation {
            visibleChat = page.lines
            lastChatLine = last
            pendingChatReply = pendingReply
            oldestChatPosition = page.oldest
            hasOlderChat = page.hasOlder
            if clearingConversation { hasLoadedOlderChat = false }
        }
        span.record(.applied, since: applyStart)
        #if DEBUG
        var fields: [String: Any] = [
            "file": file.lastPathComponent, "status": "Committed", "elapsed": start.duration(to: .now).description,
            "changedPreferences": preferencesChanged, "clearedConversation": clearingConversation
        ]
        if oldEntries.count <= 200, next.entries.count <= 200, updating.count + appending.count <= 20,
           Self.fitsActivityBudget(entries: next.entries, chat: updating + appending) {
            let before = Set(oldEntries.map(\.id))
            let after = Set(next.entries.map(\.id))
            let previous = Dictionary(oldEntries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let encoder = JSONEncoder()
            fields["updatedChat"] = DebugActivity.payload(try? encoder.encode(updating))
            fields["addedChat"] = DebugActivity.payload(try? encoder.encode(appending))
            fields["careEvents"] = DebugActivity.payload(try? encoder.encode(next.entries.filter { previous[$0.id] != $0 }))
            fields["removedCareEvents"] = before.subtracting(after).map(\.uuidString).sorted()
        } else {
            fields["omitted"] = "Large write"
        }
        DebugActivity.shared.record(.database, "Write care ledger", fields)
        #endif
    }

    #if DEBUG
    private static func fitsActivityBudget(entries: [CareEntry], chat: [ChatLine]) -> Bool {
        var remaining = 24 * 1_024
        func consume(_ text: String?) -> Bool {
            guard let text else { return true }
            let bytes = text.utf8.prefix(remaining + 1).count
            guard bytes <= remaining else { return false }
            remaining -= bytes
            return true
        }
        func consumeEntry(_ entry: CareEntry) -> Bool {
            consume(entry.notes) && consume(entry.milk) && consume(entry.side) && consume(entry.sleepLabel)
        }
        guard entries.allSatisfy(consumeEntry) else { return false }
        return chat.allSatisfy { line in
            let pending = line.pendingEntries ?? []
            return pending.count <= 10 && consume(line.text) && pending.allSatisfy(consumeEntry)
        }
    }

    private func logLedgerFailure(_ title: String, _ error: Error, since start: ContinuousClock.Instant) {
        let failure = error as NSError
        let code = (error as? CareDatabase.Failure).map { Int($0.code) } ?? failure.code
        DebugActivity.shared.record(.database, title, level: .error, [
            "status": "Failed", "elapsed": start.duration(to: .now).description,
            "errorDomain": failure.domain, "errorCode": code
        ])
    }
    #endif
}

#if DEBUG
extension CareStore {
    func inspectLedger() async throws -> [InspectorCollection] {
        _ = try requireDatabase()
        let file = self.file
        let worker = Task.detached(priority: .utility) { try Self.inspectLedger(at: file) }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated static func inspectLedger(at file: URL) throws -> [InspectorCollection] {
        let span = HealthDiagnostics.begin(.inspector)
        let (saved, lines, journal, priorActions) = try span.measure(.inspectorRead, classify: CareDatabase.diagnosticFailure) {
            try Task.checkCancellation()
            let database = try CareDatabase(file: file, readOnly: true)
            return try database.transaction(readOnly: true) {
                (try Self.readState(from: database), try database.readChat(),
                 try database.readRecords(AgentAction.self, from: .agentActions),
                 try database.readMessageActions(MessageAction.self))
            }
        }
        return try span.measure(.inspectorFormat) {
            try Task.checkCancellation()
            return Self.inspectorCollections(saved: saved, lines: lines, journal: journal, priorActions: priorActions)
        }
    }

    private nonisolated static func inspectorCollections(saved: State, lines: [ChatLine], journal: [AgentAction],
                                                         priorActions: [(UUID, MessageAction)]) -> [InspectorCollection] {
        let care = saved.entries.map(InspectorRecord.init(care:))
        let chat = lines.map { line in
            InspectorRecord(line.caregiver ? "Caregiver" : "Pip", date: line.date, value: line)
        }
        let messageDates = Dictionary(lines.map { ($0.id, $0.date) }, uniquingKeysWith: { first, _ in first })
        let recorded = Set(journal.compactMap(\.messageID))
        let legacy = priorActions.compactMap { id, action in
            if recorded.contains(id) { return nil as InspectorRecord? }
            return InspectorRecord("Legacy action history", subtitle: id.uuidString, date: messageDates[id], value: action)
        }
        let actions = journal.map {
            InspectorRecord("Agent action", subtitle: $0.name, date: $0.date, value: $0)
        } + legacy
        let reminders = saved.checkIns.map(InspectorRecord.init(reminder:))
        let handoffs = saved.handoffs.map(InspectorRecord.init(handoff:))
        let links = [
            saved.preferences.lastChatEntry.map { InspectorRecord("Last chat entry", value: $0) },
            saved.preferences.lastChatWriter.map { InspectorRecord("Last chat writer", value: $0) },
            saved.preferences.hiddenSuggestion.map { InspectorRecord("Dismissed suggestion", value: $0) },
            saved.preferences.photoFile.map { InspectorRecord("Photo file ID", value: $0) }
        ].compactMap { $0 }

        return [
            InspectorCollection("Care events", records: care),
            InspectorCollection("Conversation", records: chat),
            InspectorCollection("Agent actions", records: actions),
            InspectorCollection("Reminders", records: reminders),
            InspectorCollection("Active nap", records: saved.preferences.napStart.map {
                [InspectorRecord("Nap started", date: $0, value: $0)]
            } ?? []),
            InspectorCollection("Handoffs", records: handoffs),
            InspectorCollection("Baby profile", records: saved.preferences.profile.map {
                [InspectorRecord("Profile", value: $0)]
            } ?? []),
            InspectorCollection("Approved routine", records: saved.preferences.routine.map {
                [InspectorRecord("Routine", value: $0)]
            } ?? []),
            InspectorCollection("Saved bottle amount", records: saved.preferences.savedBottleAmount.map {
                [InspectorRecord("Bottle amount", value: $0)]
            } ?? []),
            InspectorCollection("Record links and state", records: links),
            InspectorCollection("Reminder suggestions", records: saved.reminderSuggestions.map {
                InspectorRecord("Reminder suggestion", subtitle: $0.title, date: $0.due, value: $0)
            })
        ]
    }

    var inspectorDirectory: URL { file.deletingLastPathComponent() }

    func prepareDatabaseExport() throws -> URL {
        let database = try requireDatabase()
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let snapshot = folder.appending(path: Self.databaseFilename)
        do {
            try database.backup(to: snapshot)
            return snapshot
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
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
