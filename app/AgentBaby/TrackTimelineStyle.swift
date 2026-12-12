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

struct ThemedPage: ViewModifier {
    @AppStorage(AppPreference.nightAppearance.rawValue) private var forest = AppPreference.nightAppearance.defaultValue

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { ThemeBackdrop(forest: forest) }
    }
}

struct TimelineEdgeWash: View {
    enum Strength { case controls, reminders }

    let edge: VerticalEdge
    let strength: Strength
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var tint: Color {
        appearance == .dark
            ? Color(red: 0.08, green: 0.19, blue: 0.15)
            : Color(red: 0.95, green: 0.92, blue: 0.98)
    }

    var body: some View {
        let outer: Alignment = edge == .top ? .top : .bottom
        let opacity = strength == .controls ? 0.78 : 0.26
        GeometryReader { viewport in
            if reduceTransparency {
                tint
            } else {
                Rectangle()
                    .fill(.regularMaterial)
                    .overlay { tint.opacity(opacity) }
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.74),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: edge == .top ? .top : .bottom,
                            endPoint: edge == .top ? .bottom : .top
                        )
                    }
                    .frame(height: viewport.size.height + 20)
                    .frame(maxHeight: .infinity, alignment: outer)
            }
        }
        .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum CalendarTiming {
    static func relative(_ date: Date, to now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        let minutes = Int(seconds > 0 ? ceil(seconds / 60) : floor(-seconds / 60))
        guard minutes > 0 else { return AppLocalization.text("just now") }
        let duration = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(AppLocalization.locale))
        return seconds > 0 ? AppLocalization.text("in \(duration)") : AppLocalization.text("\(duration) ago")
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

struct TrackBubbleSurface: ViewModifier {
    var caregiver = false
    var forest = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var fill: Color {
        guard caregiver else { return Color(red: 251 / 255, green: 251 / 255, blue: 245 / 255) }
        return forest
            ? Color(red: 216 / 255, green: 233 / 255, blue: 183 / 255)
            : Color(red: 0.86, green: 0.78, blue: 0.95)
    }

    func body(content: Content) -> some View {
        let outline = RoundedRectangle(cornerRadius: 26, style: .continuous)
        content
            .foregroundStyle(Color(red: 23 / 255, green: 56 / 255, blue: 44 / 255))
            .background {
                if reduceTransparency {
                    outline.fill(fill)
                } else {
                    outline.fill(.ultraThinMaterial)
                        .overlay { outline.fill(fill.opacity(0.8)) }
                }
            }
    }
}

struct TrackTurnRow<Content: View>: View {
    let caregiver: Bool
    let timestamp: Date?
    let forest: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if caregiver { Spacer(minLength: timestamp == nil ? 48 : 0); stamp }
            VStack(alignment: .leading, spacing: 3) { content }
                .font(.custom(CareTypography.medium, size: 18, relativeTo: .body))
                .padding(.horizontal, 13).padding(.vertical, 10)
                .modifier(TrackBubbleSurface(caregiver: caregiver, forest: forest))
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
