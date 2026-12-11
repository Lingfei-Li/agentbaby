import Foundation

struct SampleCareWeek: Codable {
    var entries: [CareEntry] = []
    var checkIns: [AgreedCheckIn] = []
    var handoffs: [HandoffSnapshot] = []

    private struct Row: Decodable {
        enum Category: String, Decodable { case feed, diaper, sleep, checkin, handoff }
        let day: Int
        let at: String
        let category: Category
        let kind, detail, end, title, caregiver, note: String?
        let unit: BottleUnit?
        let amount: Int?
    }

    static func load(ending date: Date = .now, calendar: Calendar = .current) throws -> Self {
        guard let url = Bundle.main.url(forResource: "sample-care-week", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
        let anchor = calendar.startOfDay(for: date)
        func instant(_ time: String, dayOffset: Int) throws -> Date {
            let parts = time.split(separator: ":")
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                  let day = calendar.date(byAdding: .day, value: dayOffset, to: anchor) else {
                throw CocoaError(.coderReadCorrupt)
            }
            var components = calendar.dateComponents([.era, .year, .month, .day], from: day)
            components.hour = hour
            components.minute = minute
            guard let instant = calendar.date(from: components) else { throw CocoaError(.coderReadCorrupt) }
            return instant
        }
        var week = Self()
        for row in rows {
            let at = try instant(row.at, dayOffset: row.day)
            switch row.category {
            case .feed:
                let bottle = row.kind == "Bottle"
                week.entries.append(CareEntry(kind: bottle ? .bottle : .nursing, date: at,
                    milk: bottle ? row.detail : nil, side: bottle ? nil : row.detail?.lowercased(), amount: row.amount.map { Decimal($0) },
                    unit: row.unit ?? .ml, isSample: true))
            case .sleep:
                guard let until = row.end else { throw CocoaError(.coderReadCorrupt) }
                let end = try instant(until, dayOffset: row.day + (until < row.at ? 1 : 0))
                week.entries.append(CareEntry(kind: .nap, date: at, end: end, isSample: true, sleepLabel: row.kind))
            case .diaper:
                guard let kind = row.kind?.lowercased(), let diaper = CareEntry.Diaper(rawValue: kind) else {
                    throw CocoaError(.coderReadCorrupt)
                }
                week.entries.append(CareEntry(kind: .diaper, date: at, diaper: diaper, isSample: true))
            case .checkin:
                guard let title = row.title else { throw CocoaError(.coderReadCorrupt) }
                week.checkIns.append(AgreedCheckIn(id: UUID(), title: title, due: at, isSample: true,
                                                   isUpcomingSample: row.day > 0))
            case .handoff:
                guard let author = row.caregiver else { throw CocoaError(.coderReadCorrupt) }
                week.handoffs.append(HandoffSnapshot(id: UUID().uuidString, date: at, author: author,
                    entries: [], napStart: nil, routine: nil, checkIns: [], isSample: true, note: row.note))
            }
        }
        return week
    }
}
