import Foundation

@main
struct SampleWeekChecks {
    struct Failure: Error { let message: String }
    static func check(_ value: Bool, _ message: String) throws {
        if !value { throw Failure(message: message) }
    }

    @MainActor static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // The fixture’s day -5 has a 02:18 feed. In this week that hour is skipped.
        let finalDay = calendar.date(from: DateComponents(year: 2026, month: 3, day: 13))!
        let sample = try SampleCareWeek.load(ending: finalDay, calendar: calendar)
        try check(sample.entries.count == 72 && sample.handoffs.count == 4 && sample.checkIns.count == 4, "fixture counts")
        let overnight = sample.entries.filter {
            guard let end = $0.end else { return false }
            return !calendar.isDate($0.date, inSameDayAs: end)
        }
        try check(overnight.count == 7 && overnight.allSatisfy { $0.end! > $0.date }, "overnight intervals")
        let future = sample.checkIns.first { $0.isUpcomingSample == true }!
        let later = calendar.date(byAdding: .day, value: 3, to: finalDay)!
        let next = future.displayed(at: later, calendar: calendar)
        try check(next.id == future.id && calendar.dateComponents([.hour, .minute], from: next.due).minute == 30 &&
                  calendar.isDate(next.due, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: later)!),
                  "future sample stays visible on later dates")
        let feed = sample.entries.first { $0.amount == 60 && $0.milk == "Formula" }!
        let parts = calendar.dateComponents([.day, .hour, .minute], from: feed.date)
        try check(parts.day == 8 && parts.hour == 3 && parts.minute == 18, "spring clock shift")
        try check(sample.entries.filter { $0.side == "left then right" }.count == 1, "both nursing sides")
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CareStore(storageDirectory: directory)
        let original = store.calendarSample
        try check(original?.entries.count == 72 && store.entries.isEmpty, "separate samples on first launch")
        try checkFixtureIsNotStored(in: directory)
        let reopen = CareStore(storageDirectory: directory)
        try check(reopen.calendarSample?.entries.map(\.id) == original?.entries.map(\.id), "preserve sample identities on relaunch")
        try store.saveProfile(BabyProfile(name: "Synthetic profile"))
        try store.setRoutine("Synthetic routine")
        try store.startNap()
        let oldEntry = CareEntry(kind: .diaper)
        try store.save([oldEntry])
        try check(store.calendarSample == nil, "prefer personal records")
        let resetTime = Calendar.current.startOfDay(for: finalDay).addingTimeInterval(12 * 3600)
        try store.resetToSampleData(now: resetTime)
        try check(store.calendarSample == nil && !store.entries.contains(oldEntry) &&
                  Set(store.entries.map(\.kind)) == Set(CareKind.allCases) &&
                  store.entries.allSatisfy { ($0.end ?? $0.date) <= resetTime && $0.isSample != true }, "replace local care with completed saved events")
        try check(store.napStart == nil && store.undoIDs.isEmpty, "clear the active nap and undo state")
        try check(store.checkIns.count == 4 && store.checkIns.contains { $0.due > resetTime }, "seed normal reminders")
        try check(!store.handoffs.isEmpty && store.handoffs.allSatisfy { handoff in
            handoff.date <= resetTime && !handoff.entries.isEmpty && handoff.entries.allSatisfy { store.entries.contains($0) }
        }, "save past handoffs with care from the ledger")
        try check(store.visibleChat.count == 10 && store.visibleChat.allSatisfy { $0.date < resetTime }, "seed saved chat")
        let seeded = CareStore(storageDirectory: directory)
        try check(seeded.entries == store.entries && seeded.checkIns == store.checkIns && seeded.handoffs == store.handoffs &&
                  seeded.visibleChat.map(\.id) == store.visibleChat.map(\.id), "relaunch preserves seeded rows")
        try store.resetToSampleData(now: resetTime)
        try check(store.entries.count == seeded.entries.count && Set(store.entries.map(\.id)).isDisjoint(with: seeded.entries.map(\.id)) &&
                  store.visibleChat.count == seeded.visibleChat.count, "repeated resets replace seeded rows")
        try check(store.profile.name == "Synthetic profile" && store.routine == "Synthetic routine", "preserve profile and routine")
        try checkLegacyFixtureMigration(ending: finalDay)
        let reminderDirectory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: reminderDirectory) }
        try checkReminderDecisions(in: reminderDirectory, now: finalDay)
        print("Passed local sample dates, DST, overnight intervals, persistence, reminder decisions, separation and reset.")
    }

    private static func checkFixtureIsNotStored(in directory: URL) throws {
        struct PreviewPreferences: Decodable {
            let sampleWeek: SampleCareWeek?
            let sampleAnchor: Date?
        }
        let database = try CareDatabase(file: directory.appending(path: CareDatabase.filename))
        let preferences = try database.readPreferences(PreviewPreferences.self)
        try check(preferences?.sampleWeek == nil && preferences?.sampleAnchor != nil,
                  "persist only the sample preview anchor")
    }

    @MainActor private static func checkLegacyFixtureMigration(ending date: Date) throws {
        struct LegacyLedger: Encodable {
            let entries: [CareEntry]
            let sampleWeek: SampleCareWeek
        }
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let confirmed = CareEntry(kind: .diaper, date: date, diaper: .dryCheck)
        let legacy = LegacyLedger(entries: [confirmed], sampleWeek: try SampleCareWeek.load(ending: date))
        try JSONEncoder().encode(legacy).write(to: directory.appending(path: "records.json"))
        let store = CareStore(storageDirectory: directory)
        try check(store.entries == [confirmed] && store.calendarSample == nil, "migrate samples without touching confirmed care")
        try checkFixtureIsNotStored(in: directory)
    }

    @MainActor private static func checkReminderDecisions(in directory: URL, now: Date) throws {
        let store = CareStore(storageDirectory: directory)
        let due = now.addingTimeInterval(1_800)
        guard let accepted = try store.proposeReminderSuggestion(title: "Pack a bottle", due: due, source: "feed"),
              let declined = try store.proposeReminderSuggestion(title: "Review my nap", due: due, source: "nap"),
              let expired = try store.proposeReminderSuggestion(title: "Review my diaper", due: now, source: "diaper") else {
            throw Failure(message: "missing suggestions")
        }
        let repeated = try store.proposeReminderSuggestion(title: "Pack a bottle", due: due, source: "feed")
        try check(repeated?.id == accepted.id && store.checkIns.isEmpty, "deduplication and no reminder before acceptance")
        let reopened = CareStore(storageDirectory: directory)
        try check(reopened.pendingReminderSuggestions.count == 3, "pending suggestions survive reopening")
        let didAccept = try reopened.resolveReminderSuggestion(accepted.id, decision: .accepted, now: now)
        let didDecline = try reopened.resolveReminderSuggestion(declined.id, decision: .declined, now: now)
        let didAcceptExpired = try reopened.resolveReminderSuggestion(expired.id, decision: .accepted, now: now)
        let didRepeat = try reopened.resolveReminderSuggestion(accepted.id, decision: .accepted, now: now)
        try check(didAccept && didDecline && !didAcceptExpired && !didRepeat, "resolve only pending, future suggestions")
        let resolved = CareStore(storageDirectory: directory)
        try check(resolved.checkIns.map(\.id) == [accepted.id] && resolved.checkIns.first?.due == due &&
                  resolved.pendingReminderSuggestions.map(\.id) == [expired.id], "persist the reminder and its decision together")
        let declinedAgain = try resolved.proposeReminderSuggestion(title: "Review my nap", due: due, source: "nap")
        try check(declinedAgain == nil, "do not recreate a decided suggestion")
        try resolved.resetToSampleData(now: now)
        let reset = CareStore(storageDirectory: directory)
        try check(!reset.checkIns.contains { $0.id == accepted.id } && reset.pendingReminderSuggestions.isEmpty,
                  "reset replaces saved reminders and clears prior proposals")
    }
}
