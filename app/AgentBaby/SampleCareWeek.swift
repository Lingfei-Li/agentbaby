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
        for (index, row) in rows.enumerated() {
            guard let rowNumber = UInt32(exactly: index) else { throw CocoaError(.coderReadCorrupt) }
            let id = UUID(uuid: (0xA6, 0x3B, 0xAE, 0xE2, 0x0F, 0xD7, 0x43, 0xE1, 0x90, 0xAC, 0, 0,
                                 UInt8(truncatingIfNeeded: rowNumber >> 24), UInt8(truncatingIfNeeded: rowNumber >> 16),
                                 UInt8(truncatingIfNeeded: rowNumber >> 8), UInt8(truncatingIfNeeded: rowNumber)))
            let at = try instant(row.at, dayOffset: row.day)
            switch row.category {
            case .feed:
                let bottle = row.kind == "Bottle"
                week.entries.append(CareEntry(id: id, kind: bottle ? .bottle : .nursing, date: at,
                    milk: bottle ? row.detail : nil, side: bottle ? nil : row.detail?.lowercased(), amount: row.amount.map { Decimal($0) },
                    unit: row.unit ?? .ml, isSample: true))
            case .sleep:
                guard let until = row.end else { throw CocoaError(.coderReadCorrupt) }
                let end = try instant(until, dayOffset: row.day + (until < row.at ? 1 : 0))
                week.entries.append(CareEntry(id: id, kind: .nap, date: at, end: end, isSample: true, sleepLabel: row.kind))
            case .diaper:
                guard let kind = row.kind?.lowercased(), let diaper = CareEntry.Diaper(rawValue: kind) else {
                    throw CocoaError(.coderReadCorrupt)
                }
                week.entries.append(CareEntry(id: id, kind: .diaper, date: at, diaper: diaper, isSample: true))
            case .checkin:
                guard let title = row.title else { throw CocoaError(.coderReadCorrupt) }
                week.checkIns.append(AgreedCheckIn(id: id, title: title, due: at, isSample: true,
                                                   isUpcomingSample: row.day > 0))
            case .handoff:
                guard let author = row.caregiver else { throw CocoaError(.coderReadCorrupt) }
                week.handoffs.append(HandoffSnapshot(id: id.uuidString, date: at, author: author,
                    entries: [], napStart: nil, routine: nil, checkIns: [], isSample: true, note: row.note))
            }
        }
        return week
    }
}

struct SampleChatTurn: Identifiable {
    let id: Int
    let date: Date
    let caregiver: Bool
    let text: String

    static func yesterday(relativeTo today: Date = .now, calendar: Calendar = .current) -> [Self] {
        let day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: today)) ?? today
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func time(_ hour: Int, _ minute: Int) -> String { at(hour, minute).formatted(date: .omitted, time: .shortened) }
        let pairs: [(Int, Int, String, String)] = [
            (6, 51, "70 mL expressed milk just now.", "I logged 70 mL of expressed milk at \(time(6, 50))."),
            (7, 2, "Changed a dirty diaper at \(time(6, 38)).", "I logged the dirty diaper at \(time(6, 38))."),
            (10, 7, "She woke from her nap. It started at \(time(8, 54)).", "I logged my nap from \(time(8, 54)) to \(time(10, 6)). 1 hour 12 minutes."),
            (17, 25, "Remind me in 30 minutes to pack milk for tomorrow.", "I’ll remind you at \(time(17, 55)) to pack my milk."),
            (18, 43, "What should Sam know for the evening shift?", "My last nap ended at \(time(15, 10)). My changing bag is packed.")
        ]
        return pairs.enumerated().flatMap { i, pair in
            [Self(id: 2*i, date: at(pair.0, pair.1), caregiver: true, text: pair.2),
             Self(id: 2*i+1, date: at(pair.0, pair.1), caregiver: false, text: pair.3)]
        }
    }
}

struct SampleCareExchange {
    let message: ChatLine
    let reply: ChatLine
    let actionName: String
    let entry: CareEntry?

    private init(at date: Date, message: String, reply: String, actionName: String, entry: CareEntry? = nil) {
        self.message = ChatLine(date: date, caregiver: true, text: message)
        self.reply = ChatLine(date: date.addingTimeInterval(2), caregiver: false, text: reply, verifiedTrackingReply: true)
        self.actionName = actionName
        self.entry = entry
    }

    static func recent(relativeTo now: Date) -> [Self] {
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-60 * minutes) }

        let nursing = CareEntry(kind: .nursing, date: ago(265), side: "left", nursingMinutes: 12)
        let nap = CareEntry(kind: .nap, date: ago(215), end: ago(151))
        let bottle = CareEntry(kind: .bottle, date: ago(107), milk: "Breast milk", amount: 80)
        let diaper = CareEntry(kind: .diaper, date: ago(47), diaper: .wet)
        return [
            Self(at: ago(253), message: "Nursed on the left for 12 minutes.",
                 reply: "I logged my 12-minute nursing session on the left.", actionName: "logNursing", entry: nursing),
            Self(at: ago(150), message: "Just woke up from a 64-minute nap.",
                 reply: "I logged my 64-minute nap.", actionName: "logNap", entry: nap),
            Self(at: bottle.date, message: "Finished an 80 mL bottle of breast milk.",
                 reply: "I logged my 80 mL bottle of breast milk.", actionName: "logBottle", entry: bottle),
            Self(at: diaper.date, message: "Changed a wet diaper.",
                 reply: "I logged my wet diaper.", actionName: "logDiaper", entry: diaper),
            Self(at: ago(34), message: "How much was the last bottle?",
                 reply: "My last bottle was 80 mL of breast milk.", actionName: "latestBottle")
        ]
    }
}
