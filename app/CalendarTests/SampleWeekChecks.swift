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
        let reopen = CareStore(storageDirectory: directory)
        try check(reopen.calendarSample?.entries.map(\.id) == original?.entries.map(\.id), "preserve sample identities on relaunch")
        try store.saveProfile(BabyProfile(name: "Synthetic profile"))
        try store.setRoutine("Synthetic routine")
        try store.startNap()
        try store.save([CareEntry(kind: .diaper)])
        try check(store.calendarSample == nil, "prefer personal records")
        try store.resetToSampleWeek()
        try check(store.calendarSample?.entries.count == 72 && store.entries.isEmpty && store.chat.isEmpty &&
                  store.napStart == nil && store.undoIDs.isEmpty, "replace local care")
        try check(store.profile.name == "Synthetic profile" && store.routine == "Synthetic routine", "preserve profile and routine")
        print("Passed local sample dates, DST, overnight intervals, persistence, separation and reset.")
    }
}
