import Foundation

struct PipReminderCommand: Codable, Sendable {
    enum Day: String, Codable, Sendable { case today, tomorrow, nextOccurrence }

    enum Timing: Codable, Sendable {
        case relative(seconds: Int)
        case clock(hour: Int, minute: Int, day: Day)
    }

    let title: String
    let timing: Timing

    private static let creation = #/(?i)^\s*(?:(?:in|after)\s+(?:\d{1,5}|[a-z]+)\s+(?:minutes?|mins?|hours?|hrs?|days?)\s*[, ]\s*)?(?:please\s+)?(?:(?:can|could|would|will)\s+you\s+(?:please\s+)?|i\s+(?:need|want)\s+you\s+to\s+)?(?:remind\s+me|(?:set|make|add|create|schedule)\s+(?:me\s+)?(?:a\s+)?reminder)\b/#

    static func requestsCreation(in submitted: String) -> Bool {
        submitted.contains(creation)
    }

    /// The model selects the tool. These checks bind its arguments to the caregiver's request.
    func validatedTitle(in submitted: String) -> String? {
        func normalizedWords(_ text: String) -> String {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = normalizedWords(text)
        guard !words.isEmpty, !["today", "tomorrow", "reminder", "please"].contains(words), text.count <= 160,
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let request = submitted.firstMatch(of: Self.creation),
              !scheduleText(in: submitted).contains(#/(?i)\b(?:if|when|every|each|daily|weekly|monthly)\b/#),
              " \(normalizedWords(String(submitted[request.range.upperBound...]))) ".contains(" \(words) ")
        else { return nil }
        return text
    }

    static func isTimingReply(_ text: String) -> Bool {
        text.wholeMatch(of: #/(?i)\s*(?:in\s+(?:(?:\d{1,5}|[a-z]+)\s+(?:minutes?|mins?|hours?|hrs?|days?)|half\s+an?\s+hour)|(?:(?:today|tomorrow)\s+)?at\s+\d{1,2}(?::\d{2})?\s*(?:a\.?m\.?|p\.?m\.?)?(?:\s+(?:today|tomorrow))?)(?:,?\s*please)?[.!]?\s*/#) != nil
    }

    func validatedDue(in submitted: String, after reference: Date, calendar: Calendar = .current) -> Date? {
        let schedule = scheduleText(in: submitted)
        guard !schedule.contains(#/(?i)\bor\s+(?:in\s+|at\s+)?(?:\d|today\b|tomorrow\b)|\b(?:if|when|every|each|daily|weekly|monthly)\b/#)
        else { return nil }
        switch timing {
        case let .relative(seconds):
            let delays = Self.explicitDelays(in: schedule)
            guard (60...31_536_000).contains(seconds), delays == Set([seconds]) else { return nil }
            return reference.addingTimeInterval(TimeInterval(seconds))
        case let .clock(hour, minute, day):
            guard (0...23).contains(hour), (0...59).contains(minute),
                  Self.hasExplicitClock(hour: hour, minute: minute, day: day, in: schedule) else { return nil }
            let components = DateComponents(hour: hour, minute: minute, second: 0)
            let boundary: Date
            if day == .tomorrow {
                guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: reference) else { return nil }
                boundary = calendar.startOfDay(for: tomorrow).addingTimeInterval(-1)
            } else {
                boundary = reference
            }
            guard let due = calendar.nextDate(after: boundary, matching: components, matchingPolicy: .strict) else { return nil }
            if day != .nextOccurrence,
               !calendar.isDate(due, inSameDayAs: boundary.addingTimeInterval(day == .tomorrow ? 1 : 0)) { return nil }
            return due
        }
    }

    private func scheduleText(in submitted: String) -> String {
        var schedule = submitted
        if let taskRange = schedule.range(of: title, options: [.caseInsensitive, .diacriticInsensitive]) {
            schedule.removeSubrange(taskRange)
        }
        return schedule
    }

    private static func explicitDelays(in submitted: String) -> Set<Int> {
        let words = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                     "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
        let matches = submitted.matches(of: #/(?i)\b(?:in|after)\s+(\d{1,5}|[a-z]+)\s+(minutes?|mins?|hours?|hrs?|days?)\b/#)
        var delays = Set(matches.compactMap { match -> Int? in
            guard let value = Int(match.1) ?? words[match.1.lowercased()], value > 0 else { return nil }
            let unit = match.2.lowercased()
            let multiplier = unit.hasPrefix("day") ? 86_400 : (unit.hasPrefix("h") ? 3_600 : 60)
            return value * multiplier
        })
        if submitted.contains(#/(?i)\b(?:in|after)\s+half\s+an?\s+hour\b/#) { delays.insert(1_800) }
        return delays
    }

    private static func hasExplicitClock(hour: Int, minute: Int, day: Day, in submitted: String) -> Bool {
        let today = submitted.contains(#/(?i)\btoday\b/#)
        let tomorrow = submitted.contains(#/(?i)\btomorrow\b/#)
        guard !(today && tomorrow),
              day == (today ? .today : (tomorrow ? .tomorrow : .nextOccurrence)) else { return false }
        let clocks = submitted.matches(of: #/(?i)\b(?:at|for)\s+(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)?(?![\d:])/#)
        return clocks.count == 1 && clocks.contains { clock in
            guard let statedHour = Int(clock.1), (clock.2.flatMap { Int($0) } ?? 0) == minute else { return false }
            if let meridiem = clock.3?.lowercased() {
                return (1...12).contains(statedHour) && statedHour % 12 + (meridiem.hasPrefix("p") ? 12 : 0) == hour
            }
            return (statedHour == 0 || statedHour > 12) && statedHour == hour
        }
    }
}
