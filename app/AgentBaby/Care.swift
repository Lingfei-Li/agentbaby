import Foundation
import Observation

enum CareKind: String, CaseIterable, Codable, Identifiable {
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

enum BottleUnit: String, CaseIterable, Codable, Identifiable {
    case ml = "mL"
    case oz = "fl oz"
    var id: Self { self }
}

struct CareEntry: Codable, Identifiable {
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

    enum Diaper: String, CaseIterable, Codable, Identifiable {
        case unspecified, wet, dirty, both
        var id: Self { self }
        var label: LocalizedStringResource {
            switch self {
            case .unspecified: "Unspecified"
            case .wet: "Wet"
            case .dirty: "Dirty"
            case .both: "Both"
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
            return entry
        }
        return entries.count == clauses.count ? entries : nil
    }

    private static func draft(from text: String) -> CareEntry? {
        if text.contains(/\b(diaper|nappy)\b/) {
            var entry = CareEntry(kind: .diaper)
            if text.contains(/\bboth\b/) || (text.contains("wet") && text.contains("dirty")) {
                entry.diaper = .both
            } else if text.contains(/\bwet\b/) {
                entry.diaper = .wet
            } else if text.contains(/\bdirty\b/) {
                entry.diaper = .dirty
            }
            return entry
        }
        if text.contains(/\b(nursing|nursed|breastfeed|breastfeeding|breastfed)\b/) {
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

struct AgreedCheckIn: Codable, Identifiable {
    let id: UUID
    var title: String
    var due: Date
}

@MainActor @Observable
final class CareStore {
    private struct State: Codable {
        var entries: [CareEntry] = []
        var checkIns: [AgreedCheckIn]?
        var napStart: Date?
        var profile: BabyProfile?
        var routine: String?
        var chat: [ChatLine]?
        var photoFile: UUID?
        var hiddenSuggestion: String?
    }

    private let file: URL
    private var state = State()
    private(set) var unavailable = false
    private(set) var undoIDs: Set<UUID> = []

    var entries: [CareEntry] { state.entries.sorted { $0.date > $1.date } }
    var napStart: Date? { state.napStart }

    var checkIns: [AgreedCheckIn] { (state.checkIns ?? []).sorted { $0.due < $1.due } }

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

    func appendChat(_ lines: [ChatLine], replacingDraft id: UUID? = nil) throws {
        var next = state
        var thread = chat
        if let id, let index = thread.firstIndex(where: { $0.id == id }) { thread[index].pendingEntries = nil }
        next.chat = thread + lines
        try persist(next)
    }

    func updateReply(_ id: UUID, text: String) throws {
        var next = state
        guard let index = next.chat?.firstIndex(where: { $0.id == id && !$0.caregiver }) else { return }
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
            try encoder.encode(photos).write(to: photoURL(newID), options: [.atomic, .completeFileProtection])
        }
        next.photoFile = newID
        do { try persist(next) }
        catch {
            if let newID { try? FileManager.default.removeItem(at: photoURL(newID)) }
            throw error
        }
        self.photos = photos
        if let oldID { try? FileManager.default.removeItem(at: photoURL(oldID)) }
    }

    private func photoURL(_ id: UUID) -> URL {
        file.deletingLastPathComponent().appending(path: "photos-" + id.uuidString + ".plist")
    }

    var profile: BabyProfile { state.profile ?? BabyProfile() }
    var showProfilePrompt: Bool {
        profile.birthDate == nil || profile.weight == nil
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

    init() {
        var directoryName = "LocalCare"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            directoryName = "LocalCareTests"
        }
        #endif
        file = URL.applicationSupportDirectory.appending(path: directoryName).appending(path: "records.json")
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
        } catch {
            unavailable = true
        }
    }

    func save(_ entries: [CareEntry], finishingNap: Bool = false, fromMessage id: UUID? = nil) throws {
        var next = state
        let existing = Set(next.entries.map(\.id))
        next.entries.append(contentsOf: entries.filter { !existing.contains($0.id) })
        let saved = entries.filter { !existing.contains($0.id) }
        if !saved.isEmpty {
            let receipt: LocalizedStringResource = saved.count == 1 ? "Entry saved." : "\(saved.count) entries saved."
            next.chat = chat + [ChatLine(caregiver: false, text: String(localized: receipt))]
        }
        if let id, let index = next.chat?.firstIndex(where: { $0.id == id }) { next.chat?[index].pendingEntries = nil }
        if finishingNap { next.napStart = nil }
        try persist(next)
        undoIDs = Set(entries.map(\.id))
    }

    func startNap() throws {
        guard state.napStart == nil else { return }
        var next = state
        next.napStart = Date()
        try persist(next)
    }

    func undo() throws {
        var next = state
        next.entries.removeAll { undoIDs.contains($0.id) }
        next.chat = chat + [ChatLine(caregiver: false, text: String(localized: "Last log removed."))]
        try persist(next)
        undoIDs = []
    }

    #if DEBUG && targetEnvironment(simulator)
    func resetSimulatorData() throws {
        let directory = file.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
    #endif

    private func persist(_ next: State) throws {
        guard !unavailable else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(next)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        state = next
    }
}
