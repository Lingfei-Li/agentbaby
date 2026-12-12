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
        func time(_ hour: Int, _ minute: Int) -> String { AppLocalization.date(at(hour, minute), .dateTime.hour().minute()) }
        let pairs: [(Int, Int, String, String)] = [
            (6, 51, AppLocalization.text("70 mL expressed milk just now."), AppLocalization.text("I logged 70 mL of expressed milk at \(time(6, 50)).")),
            (7, 2, AppLocalization.text("Changed a dirty diaper at \(time(6, 38))."), AppLocalization.text("I logged the dirty diaper at \(time(6, 38)).")),
            (10, 7, AppLocalization.text("She woke from her nap. It started at \(time(8, 54))."), AppLocalization.text("I logged my nap from \(time(8, 54)) to \(time(10, 6)). 1 hour 12 minutes.")),
            (17, 25, AppLocalization.text("Remind me in 30 minutes to pack milk for tomorrow."), AppLocalization.text("I’ll remind you at \(time(17, 55)) to pack my milk.")),
            (18, 43, AppLocalization.text("What should Sam know for the evening shift?"), AppLocalization.text("My last nap ended at \(time(15, 10)). My changing bag is packed."))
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
            Self(at: ago(253), message: AppLocalization.text("Nursed on the left for 12 minutes."),
                 reply: AppLocalization.text("I logged my 12-minute nursing session on the left."), actionName: "logNursing", entry: nursing),
            Self(at: ago(150), message: AppLocalization.text("Just woke up from a 64-minute nap."),
                 reply: AppLocalization.text("I logged my 64-minute nap."), actionName: "logNap", entry: nap),
            Self(at: bottle.date, message: AppLocalization.text("Finished an 80 mL bottle of breast milk."),
                 reply: AppLocalization.text("I logged my 80 mL bottle of breast milk."), actionName: "logBottle", entry: bottle),
            Self(at: diaper.date, message: AppLocalization.text("Changed a wet diaper."),
                 reply: AppLocalization.text("I logged my wet diaper."), actionName: "logDiaper", entry: diaper),
            Self(at: ago(34), message: AppLocalization.text("How much was the last bottle?"),
                 reply: AppLocalization.text("My last bottle was 80 mL of breast milk."), actionName: "latestBottle")
        ]
    }
}

/// Sample provenance comes from the fixture. Ordinary user titles and notes bypass these labels.
enum SampleCareCopy {
    static let routineKey = "Keep a spare bottle and burp cloth by the rocker."
    static var routine: String { AppLocalization.text("Keep a spare bottle and burp cloth by the rocker.") }

    static func checkIn(_ title: String) -> String {
        switch title {
        case "Bottle reminder": AppLocalization.text("Bottle reminder")
        case "Pack a bottle for the morning": AppLocalization.text("Pack a bottle for the morning")
        case "Pack milk for tomorrow": AppLocalization.text("Pack milk for tomorrow")
        case "Restock the changing bag": AppLocalization.text("Restock the changing bag")
        case "Pack a spare bottle": AppLocalization.text("Pack a spare bottle")
        case "Check the spare clothes": AppLocalization.text("Check the spare clothes")
        default: title
        }
    }

    static func note(_ note: String) -> String {
        switch note {
        case "Alex is on overnight care. The afternoon bottle was expressed milk.":
            AppLocalization.text("Alex is on overnight care. The afternoon bottle was expressed milk.")
        case "Alex is taking over. My last feed was nursing on the right.":
            AppLocalization.text("Alex is taking over. My last feed was nursing on the right.")
        case "Sam has the evening shift. The changing bag is packed.":
            AppLocalization.text("Sam has the evening shift. The changing bag is packed.")
        case "Sam is taking the evening shift. The spare bottles are in the fridge.":
            AppLocalization.text("Sam is taking the evening shift. The spare bottles are in the fridge.")
        case "The last bottle and diaper change are both logged.":
            AppLocalization.text("The last bottle and diaper change are both logged.")
        default: note
        }
    }
}
