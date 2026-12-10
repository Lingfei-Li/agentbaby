import Foundation
import Observation

enum CareKind: String, CaseIterable, Codable, Identifiable {
    case bottle, diaper, nap
    var id: Self { self }
    var label: LocalizedStringResource {
        switch self {
        case .bottle: "Bottle"
        case .diaper: "Diaper"
        case .nap: "Nap"
        }
    }
    var icon: String {
        switch self {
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
            of: #"\s+(?:and then|and|then)\s+(?=(?:[^,;\n]*\b(?:bottle|diaper|nappy|nap|sleep|ml|oz)\b))|[;\n]+"#,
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
        let amount = text.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*(ml|milliliters?|fl\s*oz|oz|ounces?)\b/)
        if amount != nil || text.contains(/\bbottle\b/) {
            var entry = CareEntry(kind: .bottle)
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

    var birthDate: DateComponents?
    var weight: Decimal?
    var unit = Unit.kg
}

@MainActor @Observable
final class CareStore {
    private struct State: Codable {
        var entries: [CareEntry] = []
        var napStart: Date?
        var profile: BabyProfile?
        var routine: String?
        var hiddenSuggestion: String?
    }

    private let file: URL
    private var state = State()
    private(set) var unavailable = false
    private(set) var undoIDs: Set<UUID> = []

    var entries: [CareEntry] { state.entries.sorted { $0.date > $1.date } }
    var napStart: Date? { state.napStart }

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
            }
        } catch {
            unavailable = true
        }
    }

    func save(_ entries: [CareEntry], finishingNap: Bool = false) throws {
        var next = state
        let existing = Set(next.entries.map(\.id))
        next.entries.append(contentsOf: entries.filter { !existing.contains($0.id) })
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
        try persist(next)
        undoIDs = []
    }

    private func persist(_ next: State) throws {
        guard !unavailable else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(next)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        state = next
    }
}
