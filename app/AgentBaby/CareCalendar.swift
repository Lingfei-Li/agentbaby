import SwiftUI

enum CalendarPeriod {
    case day, week

    func interval(containing date: Date) -> DateInterval {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: self == .day ? .day : .weekOfYear, for: date)!
    }

    func shift(_ date: Date, by count: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: count * (self == .day ? 1 : 7), to: date) ?? date
    }
}

struct CareCalendar: View {
    let period: CalendarPeriod
    let date: Date
    let entries: [CareEntry]
    let compact: Bool
    var recentlySaved: Set<UUID> = []
    let checkIns: [AgreedCheckIn]
    let handoffs: [HandoffSnapshot]

    var openHandoff: (HandoffSnapshot) -> Void

    private struct Mark: Identifiable {
        let id: String
        let date: Date
        let end: Date?
        let color: Color
        let title: String
        let detail: String
        var snapshot: HandoffSnapshot? = nil
    }

    private var marks: [Mark] {
        let care = entries.map { entry in
            let color: Color = switch entry.kind {
            case .nap: .indigo
            case .diaper: .orange
            case .bottle, .nursing: .green
            }
            let detail = entry.amount.map { $0.formatted() + " " + entry.unit.rawValue }
                ?? (entry.kind == .diaper ? String(localized: entry.diaper.label) : entry.milk ?? "")
            return Mark(id: entry.id.uuidString, date: entry.date, end: entry.end, color: color,
                        title: String(localized: entry.kind.label), detail: detail)
        }
        let scheduled = checkIns.map {
            Mark(id: $0.id.uuidString, date: $0.due, end: nil, color: .teal, title: $0.title, detail: "Scheduled")
        }
        let saved = handoffs.map {
            Mark(id: "handoff-" + $0.id, date: $0.date, end: nil, color: .blue,
                 title: "Caregiver handoff", detail: $0.author, snapshot: $0)
        }
        return (care + scheduled + saved).sorted { $0.date < $1.date }
    }

    @State private var detail: Mark?
    @State private var preview: PreviewMode = .saved
    private enum PreviewMode: String, CaseIterable { case saved = "Saved care", sample = "Sample events", empty = "Empty calendar" }

    private var visibleMarks: [Mark] {
        switch preview {
        case .saved: return marks
        case .empty: return []
        case .sample:
            let day = Calendar.current.startOfDay(for: .now)
            func at(_ hour: Int, _ minute: Int) -> Date {
                Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            }
            return [
                Mark(id: "feed", date: at(8, 10), end: nil, color: .green, title: "Bottle", detail: "65 mL"),
                Mark(id: "diaper", date: at(8, 45), end: nil, color: .orange, title: "Diaper", detail: "Wet"),
                Mark(id: "nap", date: at(9, 15), end: at(10, 40), color: .indigo, title: "Nap", detail: ""),
                Mark(id: "check", date: at(11, 15), end: nil, color: .teal, title: "Bottle check-in", detail: "Scheduled")
            ]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if DEBUG && targetEnvironment(simulator)
            Picker("Calendar preview", selection: $preview) {
                ForEach(PreviewMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu).accessibilityIdentifier("calendarPreview")
            #endif
            if preview == .sample { Text("Sample calendar").font(CareTypography.captionBold) }
            if period == .day { dayGrid } else { weekGrid }
        }
        .sheet(item: $detail) { item in
            NavigationStack {
                List {
                    Text(item.date.formatted())
                    if let end = item.end { Text("Ended \(end.formatted())") }
                    if !item.detail.isEmpty { Text(item.detail) }
                }.navigationTitle(item.title)
                .toolbar { Button("Done") { detail = nil } }
            }.presentationDetents([.medium])
        }
    }

    private struct Block: Identifiable {
        let mark: Mark
        let top: CGFloat
        let height: CGFloat
        let lane: Int
        var lanes: Int = 1
        var id: String { mark.id }
    }

    private func blocks(in day: DateInterval, step: CGFloat) -> [Block] {
        var result: [Block] = []
        var group: [Block] = []
        var bottoms: [CGFloat] = []
        let height = day.duration / 3600 * step
        func flush() {
            for var block in group { block.lanes = bottoms.count; result.append(block) }
            group.removeAll()
            bottoms.removeAll()
        }
        for mark in visibleMarks where mark.date < day.end && (mark.date >= day.start || (mark.end ?? mark.date) > day.start) {
            let start = max(day.start, mark.date)
            let top = min(height - 44, start.timeIntervalSince(day.start) / 3600 * step)
            let duration = min(day.end, mark.end ?? start).timeIntervalSince(start)
            let size = min(height - top, max(44, duration / 3600 * step))
            if bottoms.allSatisfy({ $0 <= top }) { flush() }
            let lane = bottoms.firstIndex(where: { $0 <= top }) ?? bottoms.count
            if lane == bottoms.count { bottoms.append(top + size) } else { bottoms[lane] = top + size }
            group.append(Block(mark: mark, top: top, height: size, lane: lane))
        }
        flush()
        return result
    }

    private var dayGrid: some View {
        let day = CalendarPeriod.day.interval(containing: date)
        let step: CGFloat = compact ? 56 : 76
        let layout = blocks(in: day, step: step)
        let hours = Int(ceil(day.duration / 3600))
        let recent = preview == .saved ? entries.first {
            recentlySaved.contains($0.id) && day.contains($0.date)
        } : nil
        let focus = recent?.date ?? layout.first?.mark.date
            ?? (day.contains(.now) ? .now : day.start.addingTimeInterval(8 * 3600))
        let focusHour = min(hours - 1, max(0, Int(focus.timeIntervalSince(day.start) / 3600)))
        return ScrollViewReader { proxy in
            ScrollView {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(0..<hours, id: \.self) { hour in
                                HStack(alignment: .top) {
                                    Text(day.start.addingTimeInterval(Double(hour) * 3600), format: .dateTime.hour().minute())
                                        .font(CareTypography.caption2).frame(width: 57, alignment: .trailing)
                                    Rectangle().fill(.secondary.opacity(0.22)).frame(height: 1)
                                }
                                .frame(height: step, alignment: .top)
                                .id(hour)
                            }
                        }
                        ForEach(layout) { block in
                            let laneWidth = max(1, geo.size.width - 66) / CGFloat(block.lanes)
                            Button {
                                if let snapshot = block.mark.snapshot { openHandoff(snapshot) } else { detail = block.mark }
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(block.mark.title).font(CareTypography.captionBold)
                                    Text(block.mark.date, format: .dateTime.hour().minute()).font(CareTypography.caption2)
                                    if !block.mark.detail.isEmpty { Text(block.mark.detail).font(CareTypography.caption2) }
                                }.lineLimit(1).padding(.horizontal, 5)
                                .frame(width: max(1, laneWidth - 3), height: block.height, alignment: .leading)
                                .background(block.mark.color.opacity(0.2), in: .rect(cornerRadius: 5))
                                .overlay(alignment: .leading) { Rectangle().fill(block.mark.color).frame(width: 3) }
                            }.buttonStyle(.plain).accessibilityIdentifier("calendarEvent-" + block.id)
                            .offset(x: 66 + laneWidth * CGFloat(block.lane), y: block.top)
                        }
                    }
                }.frame(height: CGFloat(hours) * step)
            }
            .frame(height: compact ? 200 : 270)
            .accessibilityLabel("Hourly calendar")
            .task(id: "\(day.start)-\(step)-\(preview)-\(focusHour)-\(recent?.id.uuidString ?? "")") {
                proxy.scrollTo(focusHour, anchor: .top)
            }
        }
    }

    private var weekGrid: some View {
        VStack(spacing: 5) {
            HStack {
                Spacer().frame(width: 36)
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text(String(format: "%02d", hour)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(0..<(period == .week ? 7 : 1), id: \.self) { offset in
                if let day = Calendar.current.date(byAdding: .day, value: offset, to: period.interval(containing: date).start) {
                    HStack {
                        Text(day, format: .dateTime.weekday(.abbreviated)).frame(width: 36)
                        GeometryReader { geo in
                            let span = CalendarPeriod.day.interval(containing: day)
                            ZStack(alignment: .leading) {
                                Capsule().fill(.secondary.opacity(0.12))
                                ForEach(visibleMarks.filter { $0.date < span.end && ($0.end ?? $0.date) >= span.start }) { entry in
                                    let start = max(span.start, entry.date)
                                    let end = min(span.end, entry.end ?? start)
                                    Capsule().fill(entry.color)
                                        .frame(width: max(3, geo.size.width * end.timeIntervalSince(start) / span.duration))
                                        .offset(x: min(geo.size.width - 3, geo.size.width * start.timeIntervalSince(span.start) / span.duration))
                                }
                            }
                        }.frame(height: compact ? 7 : 18)
                    }
                }
            }
        }.font(CareTypography.caption2).accessibilityHidden(true)
    }
}
