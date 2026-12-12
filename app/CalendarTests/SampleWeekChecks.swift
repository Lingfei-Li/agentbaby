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
        try store.saveAmountTemplate("90 mL")
        try store.startNap()
        let oldEntry = CareEntry(kind: .diaper)
        try store.save([oldEntry])
        try check(store.calendarSample == nil, "prefer personal records")
        let resetTime = Calendar.current.startOfDay(for: finalDay).addingTimeInterval(12 * 3600)
        try store.resetToSampleData(now: resetTime)
        try check(store.calendarSample == nil && !store.entries.contains(oldEntry) &&
                  Set(store.entries.map(\.kind)) == Set(CareKind.allCases) &&
                  store.entries.allSatisfy { ($0.end ?? $0.date) <= resetTime && $0.isSample != true }, "replace local care with completed saved events")
        try check(store.napStart == resetTime.addingTimeInterval(-18 * 60) && store.undoIDs.count == 1,
                  "seed a running nap and an undoable entry")
        try check(store.entries.first?.date == resetTime.addingTimeInterval(-47 * 60) &&
                  store.handoffs.last?.date == resetTime.addingTimeInterval(-28 * 60), "anchor recent care and handoff to the reset time")
        try check(store.checkIns.last?.due == resetTime.addingTimeInterval(80 * 60) &&
                  store.pendingReminderSuggestions.first?.due == resetTime.addingTimeInterval(45 * 60), "anchor upcoming care to the reset time")
        try check(!store.handoffs.isEmpty && store.handoffs.allSatisfy { handoff in
            handoff.date <= resetTime && !handoff.entries.isEmpty && handoff.entries.allSatisfy { store.entries.contains($0) }
        }, "save past handoffs with care from the ledger")
        try check(store.visibleChat.count == 10 && store.visibleChat.allSatisfy { $0.date < resetTime }, "seed saved chat")
        try checkSeededTables(in: directory, store: store)
        try checkDatabaseBackup(in: directory, store: store)
        let seeded = CareStore(storageDirectory: directory)
        try check(seeded.entries == store.entries && seeded.checkIns == store.checkIns && seeded.handoffs == store.handoffs &&
                  seeded.visibleChat.map(\.id) == store.visibleChat.map(\.id), "relaunch preserves seeded rows")
        try store.resetToSampleData(now: resetTime)
        try check(store.entries.count == seeded.entries.count && Set(store.entries.map(\.id)).isDisjoint(with: seeded.entries.map(\.id)) &&
                  store.visibleChat.count == seeded.visibleChat.count, "repeated resets replace seeded rows")
        let laterReset = resetTime.addingTimeInterval(13 * 3600)
        try store.resetToSampleData(now: laterReset)
        try check(store.entries.first?.date == laterReset.addingTimeInterval(-47 * 60) &&
                  store.visibleChat.last?.date == laterReset.addingTimeInterval(-34 * 60 + 2) &&
                  store.checkIns.last?.due == laterReset.addingTimeInterval(80 * 60), "re-anchor care, chat and reminders across midnight")
        try check(store.profile.name == "Synthetic profile" && store.routine == "Synthetic routine" &&
                  store.savedBottleAmount == "90 mL", "preserve saved profile, routine and bottle template")
        try checkLegacyFixtureMigration(ending: finalDay)
        let reminderDirectory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: reminderDirectory) }
        try checkReminderDecisions(in: reminderDirectory, now: finalDay)
        print("Passed local sample dates, DST, overnight intervals, persistence, reminder decisions, separation and reset.")
    }

    @MainActor private static func checkSeededTables(in directory: URL, store: CareStore) throws {
        struct MessageActionRow: Decodable {
            let replyID: UUID
            let finished: Bool
        }

        let database = try CareDatabase(file: directory.appending(path: CareDatabase.filename))
        let suggestions = try database.readRecords(CareReminderSuggestion.self, from: .suggestions)
        let accepted = suggestions.first { $0.decision == .accepted }
        try check(suggestions.count == 3 && suggestions.contains { $0.decision == .declined } &&
                  store.checkIns.contains { $0.id == accepted?.id && $0.due == accepted?.due },
                  "populate suggestion decisions and link an accepted reminder")

        let journal = try database.readRecords(AgentAction.self, from: .agentActions)
        let messages = try database.readMessageActions(MessageActionRow.self)
        let chat = try database.readChat()
        try check(messages.count == 5 && journal.count == 5 && chat.count == 10, "populate chat and both action tables")
        try check(messages.allSatisfy { message in
            message.value.finished && store.canEditMessage(message.key) && journal.contains {
                $0.messageID == message.key && $0.replyID == message.value.replyID
            }
        }, "link action history to editable seeded messages")
        let careIDs = Set(store.entries.map(\.id))
        try check(journal.flatMap(\.recordIDs).count == 4 &&
                  journal.flatMap(\.recordIDs).allSatisfy { careIDs.contains($0) },
                  "link saved action history to actual care rows")
    }

    @MainActor private static func checkDatabaseBackup(in directory: URL, store: CareStore) throws {
        let source = try CareDatabase(file: directory.appending(path: CareDatabase.filename))
        let destination = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("sqlite")
        defer { try? FileManager.default.removeItem(at: destination) }
        try source.backup(to: destination)
        let snapshot = try CareDatabase(file: destination)
        let care = try snapshot.readRecords(CareEntry.self, from: .care)
        let chat = try snapshot.readChat()
        try check(Set(care.map(\.id)) == Set(store.entries.map(\.id)) &&
                  chat.map(\.id) == store.visibleChat.map(\.id), "export a readable snapshot of care and chat")
        try snapshot.syncRecords([], replacing: care, in: .care, id: { $0.id.uuidString }, date: \.date)
        let saved = try source.readRecords(CareEntry.self, from: .care)
        try check(saved == care, "leave the live database intact when a copy is modified")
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
        try check(!reset.checkIns.contains { $0.id == accepted.id } && reset.pendingReminderSuggestions.count == 1 &&
                  !reset.pendingReminderSuggestions.contains { $0.id == expired.id },
                  "reset replaces saved reminders and prior proposals")
        try check(reset.profile.name != nil && reset.routine != nil && reset.savedBottleAmount != nil,
                  "fill missing sample profile, routine and bottle template")
    }
}
