import SwiftUI

struct ThemeBackdrop: View {
    let forest: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: forest ? [Color(red: 0.10, green: 0.22, blue: 0.18), Color(red: 0.07, green: 0.15, blue: 0.12)] :
                [Color(red: 0.99, green: 0.97, blue: 1), Color(red: 0.93, green: 0.90, blue: 0.97), Color(red: 0.86, green: 0.82, blue: 0.93)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [forest ? Color(red: 0.15, green: 0.30, blue: 0.24) : Color(red: 0.85, green: 0.79, blue: 0.94), .clear],
                           center: forest ? .topLeading : .topTrailing, startRadius: 0, endRadius: 490)
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}

enum CalendarTiming {
    static func relative(_ date: Date, to now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        let minutes = Int(seconds > 0 ? ceil(seconds / 60) : floor(-seconds / 60))
        guard minutes > 0 else { return String(localized: "just now") }
        let duration = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return seconds > 0 ? String(localized: "in \(duration)") : String(localized: "\(duration) ago")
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

struct TrackMessageText: View {
    let text: String

    private static let measurement = try? NSRegularExpression(
        pattern: #"\b\d+(?:[.,]\d+)?\s*(?:ml|l|fl oz|oz|kg|g|lbs?|cm|mm|minutes?|mins?|hours?|hrs?)\b"#,
        options: .caseInsensitive
    )

    var body: some View {
        var styled = AttributedString(text)
        for match in Self.measurement?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let range = Range(match.range, in: text),
                  let start = AttributedString.Index(range.lowerBound, within: styled),
                  let end = AttributedString.Index(range.upperBound, within: styled) else { continue }
            styled[start..<end].font = .custom(CareTypography.bold, size: 18, relativeTo: .body)
        }
        return Text(styled)
    }
}

struct TrackTurnRow<Content: View>: View {
    let caregiver: Bool
    let timestamp: Date?
    let forest: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceTransparency) private var solid

    private var bodyColor: Color {
        if !caregiver { return Color(red: 0.98, green: 0.98, blue: 0.96) }
        return forest ? Color(red: 0.85, green: 0.91, blue: 0.72) : Color(red: 0.86, green: 0.78, blue: 0.95)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if caregiver { Spacer(minLength: timestamp == nil ? 48 : 0); stamp }
            VStack(alignment: .leading, spacing: 3) { content }
                .font(.custom(CareTypography.medium, size: 18, relativeTo: .body))
                .foregroundStyle(Color(red: 0.09, green: 0.19, blue: 0.15))
                .padding(.horizontal, 13).padding(.vertical, 10)
                .background(bodyColor.opacity(solid ? 1 : 0.88), in: .rect(cornerRadius: 18))
                .background(.thinMaterial, in: .rect(cornerRadius: 18))
            if !caregiver { stamp; Spacer(minLength: timestamp == nil ? 48 : 0) }
        }
    }

    @ViewBuilder private var stamp: some View {
        if let timestamp {
            ChatStamp(date: timestamp)
                .multilineTextAlignment(caregiver ? .trailing : .leading)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
                .frame(width: 68, alignment: caregiver ? .trailing : .leading)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}
