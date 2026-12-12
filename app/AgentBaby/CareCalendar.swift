import SwiftUI

enum CalendarPeriod: Hashable {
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

private enum CalendarCategory: String, CaseIterable {
    case feeds = "Feeds", sleep = "Sleep", diapers = "Diapers", handoffs = "Handoffs", reminders = "Reminders"

    var label: LocalizedStringResource {
        switch self {
        case .feeds: "Feeds"
        case .sleep: "Sleep"
        case .diapers: "Diapers"
        case .handoffs: "Handoffs"
        case .reminders: "Reminders"
        }
    }

    var fill: Color {
        switch self {
        case .feeds: Color(red: 216/255, green: 238/255, blue: 224/255)
        case .sleep: Color(red: 231/255, green: 226/255, blue: 246/255)
        case .diapers: Color(red: 1, green: 234/255, blue: 208/255)
        case .handoffs: Color(red: 217/255, green: 234/255, blue: 247/255)
        case .reminders: Color(red: 245/255, green: 223/255, blue: 235/255)
        }
    }

    var color: Color {
        switch self {
        case .feeds: .green
        case .sleep: .indigo
        case .diapers: .orange
        case .handoffs: .blue
        case .reminders: .pink
        }
    }
}

struct CareCalendar: View {
    @Binding var date: Date
    let entries: [CareEntry]
    let recentlySaved: Set<UUID>
    let checkIns: [AgreedCheckIn]
    let handoffs: [HandoffSnapshot]
    let openHandoff: (HandoffSnapshot) -> Void
    let completeCheckIn: (AgreedCheckIn) -> Void

    @State private var period = CalendarPeriod.day
    @State private var compact = false
    @State private var category: CalendarCategory?
    @State private var detail: Mark?
    @State private var eventListDay: Date?
    @Environment(\.colorScheme) private var appearance

    private struct Mark: Identifiable {
        let id: String
        let category: CalendarCategory
        let date: Date
        var end: Date?
        let title: String
        let detail: String
        let isSample: Bool
        var careKind: CareKind?
        var careID: UUID?
        var snapshot: HandoffSnapshot?
        var checkIn: AgreedCheckIn?

        var time: String {
            let start = AppLocalization.date(date, .dateTime.hour().minute())
            return end.map { start + " – " + AppLocalization.date($0, .dateTime.hour().minute()) } ?? start
        }

        var label: String {
            [title, time, detail, isSample ? AppLocalization.text("Sample") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }

        var identifier: String { careKind.map { "careRecord-" + $0.rawValue } ?? "calendarEvent-" + id }

        func overlaps(_ span: DateInterval) -> Bool {
            date < span.end && (date >= span.start || (end ?? date) > span.start)
        }
    }

    private var marks: [Mark] {
        let care = entries.map { entry -> Mark in
            let group: CalendarCategory = switch entry.kind {
            case .bottle, .nursing: .feeds
            case .diaper: .diapers
            case .nap: .sleep
            }
            var details: [String] = []
            if let amount = entry.amount { details.append(AppLocalization.number(amount) + " " + entry.unit.rawValue) }
            if let milk = entry.displayMilk { details.append(milk) }
            if let amount = entry.amountOffered { details.append(AppLocalization.text("Offered \(AppLocalization.number(amount)) \((entry.offeredUnit ?? entry.unit).rawValue)")) }
            if entry.kind == .diaper { details.append(AppLocalization.text(entry.diaper.label)) }
            if let side = entry.displaySide { details.append(side) }
            if let minutes = entry.nursingMinutes { details.append(Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes]).locale(AppLocalization.locale))) }
            if let notes = entry.notes { details.append(notes) }
            return Mark(id: "care-" + entry.id.uuidString, category: group, date: entry.date, end: entry.end,
                        title: entry.displaySleepLabel ?? AppLocalization.text(entry.kind.label), detail: details.joined(separator: " · "),
                        isSample: entry.isSample == true, careKind: entry.kind, careID: entry.id)
        }
        let reminders = checkIns.map { $0.displayed(at: .now) }.map {
            Mark(id: "reminder-" + $0.id.uuidString, category: .reminders, date: $0.due, title: $0.displayTitle, detail: AppLocalization.text("Scheduled"),
                 isSample: $0.isSample == true, checkIn: $0)
        }
        let snapshots = handoffs.map {
            Mark(id: "handoff-" + $0.id, category: .handoffs, date: $0.date, title: AppLocalization.text("Caregiver handoff"), detail: $0.author,
                 isSample: $0.isSample == true, snapshot: $0)
        }
        return (care + reminders + snapshots).filter { category == nil || $0.category == category }.sorted { $0.date < $1.date }
    }

    private var span: DateInterval { period.interval(containing: date) }

    var body: some View {
        let items = marks.filter { $0.overlaps(span) }
        TimelineView(.everyMinute) { clock in
            if period == .day {
                dayGrid(items, now: clock.date)
                    .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
                        let distance = drag.translation
                        guard abs(distance.width) >= 60, abs(distance.width) > abs(distance.height) * 1.5 else { return }
                        date = period.shift(date, by: distance.width < 0 ? 1 : -1)
                    })
            } else {
                weekGrid(items, now: clock.date)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) { controls(items) }
        .safeAreaInset(edge: .bottom, spacing: 0) { reminders }
        .sheet(item: $detail) { item in
            NavigationStack {
                eventDetails(item)
                    .toolbar { Button("Done") { detail = nil } }
            }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(get: { eventListDay != nil }, set: { if !$0 { eventListDay = nil } })) {
            if let day = eventListDay { compactEvents(on: day) }
        }
    }

    private func eventDetails(_ item: Mark) -> some View {
        List {
            if item.isSample { Text("Sample event") }
            TimelineView(.everyMinute) { clock in
                Text(AppLocalization.date(item.date) + " · " + CalendarTiming.relative(item.date, to: clock.date))
            }
            if let end = item.end { Text("Ended \(AppLocalization.date(end))") }
            if !item.detail.isEmpty { Text(item.detail) }
            if let snapshot = item.snapshot {
                if let note = snapshot.displayNote { Text(note) }
                ForEach(snapshot.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.kind.label).font(CareTypography.headline)
                        if let amount = entry.amount { Text("\(AppLocalization.number(amount)) \(entry.unit.rawValue)") }
                        if entry.kind == .diaper { Text(entry.diaper.label) }
                        if let minutes = entry.nursingMinutes { Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes]).locale(AppLocalization.locale))) }
                        if let side = entry.displaySide { Text(side) }
                        if let end = entry.end { Text("Ended \(AppLocalization.date(end))") }
                        Text(AppLocalization.date(entry.date))
                    }
                }
                if let start = snapshot.napStart { Text("Nap started \(AppLocalization.date(start))") }
                if let routine = snapshot.routine { Text(routine) }
                Section("Scheduled check-ins") {
                    if snapshot.checkIns.isEmpty { Text("None scheduled") }
                    ForEach(snapshot.checkIns) { check in Text(check.displayTitle + " · " + AppLocalization.date(check.due)) }
                }
            }
            if let check = item.checkIn, !item.isSample {
                Button("Complete check-in") { completeCheckIn(check); detail = nil; eventListDay = nil }
            }
        }
        .navigationTitle(item.title)
        .modifier(ThemedPage())
    }

    private func compactEvents(on day: Date) -> some View {
        let interval = CalendarPeriod.day.interval(containing: day)
        let events = marks.filter { $0.overlaps(interval) }
        return NavigationStack {
            List {
                Text(day, format: .dateTime.weekday(.wide).month().day().year())
                    .accessibilityAddTraits(.isHeader)
                if events.isEmpty { Text("No events") }
                ForEach(events) { item in
                    NavigationLink {
                        eventDetails(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(CareTypography.headline)
                            if !Calendar.current.isDate(item.date, inSameDayAs: day) {
                                Text(item.date, format: .dateTime.month().day()).font(CareTypography.caption)
                            }
                            Text(item.time).monospacedDigit()
                            if !item.detail.isEmpty { Text(item.detail) }
                            if item.isSample { Text("Sample event").font(CareTypography.caption) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(.rect)
                    }
                    .accessibilityLabel(AppLocalization.date(item.date, .dateTime.weekday(.wide).month(.wide).day().year()) + " · " + AppLocalization.text(item.category.label) + " · " + item.label)
                    .accessibilityIdentifier(item.identifier)
                }
            }
            .navigationTitle("Day events")
            .modifier(ThemedPage())
            .toolbar { Button("Done") { eventListDay = nil }.frame(minWidth: 48, minHeight: 48) }
        }
    }

    private func controls(_ items: [Mark]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Picker("Period", selection: $period) {
                    Text("Day").tag(CalendarPeriod.day)
                    Text("Week").tag(CalendarPeriod.week)
                }.pickerStyle(.segmented)
                HStack(spacing: 4) {
                    Text("Compact").font(CareTypography.captionBold).accessibilityHidden(true)
                    Toggle("Compact", isOn: $compact)
                        .labelsHidden()
                        .frame(minWidth: 48, minHeight: 48)
                        .fixedSize()
                }
            }.frame(minHeight: 48)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach([CalendarCategory.feeds, .sleep, .diapers], id: \.self) { item in
                        Button { category = category == item ? nil : item } label: {
                            chip(item.label, selected: category == item)
                        }.accessibilityAddTraits(category == item ? .isSelected : [])
                    }
                    Menu {
                        Button("All events") { category = nil }
                        Button("Handoffs") { category = .handoffs }
                        Button("Reminders") { category = .reminders }
                    } label: {
                        let extra = category.flatMap { [.handoffs, .reminders].contains($0) ? $0 : nil }
                        chip(extra?.label ?? "More", selected: extra != nil, menu: true)
                    }.accessibilityIdentifier("careCategory")
                }
            }.scrollIndicators(.hidden)
            HStack(spacing: 2) {
                let heading = period == .day ? AppLocalization.date(date, .dateTime.weekday(.abbreviated).month(.wide).day()) :
                    AppLocalization.date(span.start, .dateTime.month(.abbreviated).day()) + " – " +
                    AppLocalization.date(span.end.addingTimeInterval(-1), .dateTime.month(.abbreviated).day())
                Text(heading).font(CareTypography.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !span.contains(Date.now) { Button("Today") { date = .now }.frame(minHeight: 48) }
                Button { date = period.shift(date, by: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 48, height: 48)
                }.accessibilityLabel("Previous period")
                Button { date = period.shift(date, by: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 48, height: 48)
                }.accessibilityLabel("Next period")
            }
            if items.contains(where: { $0.isSample }) {
                Text(items.allSatisfy(\.isSample) ? "Sample calendar" : "Includes sample events")
                    .font(CareTypography.caption).foregroundStyle(.secondary).padding(.bottom, 4)
            }
            if items.isEmpty && period == .day {
                Text(entries.isEmpty && checkIns.isEmpty && handoffs.isEmpty ? "Confirmed entries will appear here." : "No events for this day.")
                    .font(CareTypography.footnote).foregroundStyle(.secondary).padding(.bottom, 5)
            }
        }
        .padding(.horizontal, 12)
        .background { TimelineEdgeWash(edge: .top, strength: .controls) }
    }

    private func chip(_ title: LocalizedStringResource, selected: Bool, menu: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(title)
            if menu { Image(systemName: "chevron.down").font(.caption2) }
        }
        .font(CareTypography.captionBold)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
        .background(selected ? Color.primary : Color.secondary.opacity(0.10), in: Capsule())
        .frame(minWidth: 48, minHeight: 48).contentShape(.rect)
    }

    private func open(_ item: Mark) {
        if let snapshot = item.snapshot { openHandoff(snapshot) } else { detail = item }
    }

    private var reminders: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let upcoming = checkIns.map { $0.displayed(at: clock.date) }.filter { $0.due >= clock.date }.sorted { $0.due < $1.due }.prefix(3)
            if !upcoming.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(upcoming) { check in
                            Button {
                                detail = Mark(id: "reminder-" + check.id.uuidString, category: .reminders, date: check.due, title: check.displayTitle,
                                              detail: AppLocalization.text("Scheduled"), isSample: check.isSample == true, checkIn: check)
                            } label: {
                                reminderCard(check, now: clock.date)
                                    .containerRelativeFrame(.horizontal) { size, _ in
                                        upcoming.count == 1 ? size : min(320, size * 0.8)
                                    }
                                    .modifier(reminderSurface)
                                    .contentShape(.rect(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("timelineReminder-\(check.id)")
                        }
                    }.scrollTargetLayout()
                }.scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
                .contentMargins(.horizontal, 12, for: .scrollContent)
                .padding(.vertical, 3)
                .background { TimelineEdgeWash(edge: .bottom, strength: .reminders) }
                .accessibilityLabel("Upcoming reminders")
            }
        }
    }

    private func reminderCard(_ check: AgreedCheckIn, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label("Next up", systemImage: "bell").font(CareTypography.captionBold)
                Text(CalendarTiming.relative(check.due, to: now)).font(CareTypography.footnote)
            }
            Text(check.displayTitle).font(CareTypography.headline)
            Text(check.due, format: .dateTime.month(.abbreviated).day().hour().minute())
                .font(CareTypography.footnote)
        }
        .foregroundStyle(appearance == .dark ? Color(red: 0.94, green: 0.97, blue: 0.92) : Color(red: 0.20, green: 0.13, blue: 0.27))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }

    private var reminderSurface: CareGlassSurface<RoundedRectangle> {
        let dark = appearance == .dark
        return CareGlassSurface(
            outline: RoundedRectangle(cornerRadius: 18),
            tint: dark ? Color(red: 0.12, green: 0.27, blue: 0.20).opacity(0.43)
                : Color(red: 0.87, green: 0.81, blue: 0.95).opacity(0.54),
            solidFill: dark ? Color(red: 0.15, green: 0.29, blue: 0.23)
                : Color(red: 0.91, green: 0.85, blue: 0.97),
            rim: dark ? Color(red: 0.64, green: 0.81, blue: 0.70).opacity(0.47)
                : Color(red: 0.60, green: 0.47, blue: 0.74).opacity(0.55)
        )
    }

    private struct Block: Identifiable {
        let mark: Mark
        let top, height: CGFloat
        let lane: Int
        var lanes = 1
        var id: String { mark.id }
    }

    private func blocks(_ items: [Mark], in day: DateInterval, step: CGFloat) -> [Block] {
        var result: [Block] = [], group: [Block] = []
        var bottoms: [CGFloat] = []
        let height = day.duration / 3600 * step
        func flush() {
            for var block in group { block.lanes = bottoms.count; result.append(block) }
            group.removeAll(); bottoms.removeAll()
        }
        for mark in items {
            let start = max(day.start, mark.date)
            let top = min(height - 48, start.timeIntervalSince(day.start) / 3600 * step)
            let duration = min(day.end, mark.end ?? start).timeIntervalSince(start)
            let size = min(height - top, max(48, duration / 3600 * step))
            if bottoms.allSatisfy({ $0 <= top }) { flush() }
            let lane = bottoms.firstIndex(where: { $0 <= top }) ?? bottoms.count
            if lane == bottoms.count { bottoms.append(top + size) } else { bottoms[lane] = top + size }
            group.append(Block(mark: mark, top: top, height: size, lane: lane))
        }
        flush()
        return result
    }

    private func dayGrid(_ items: [Mark], now: Date) -> some View {
        let day = CalendarPeriod.day.interval(containing: date)
        let step: CGFloat = compact ? 72 : 100
        let hours = Int(ceil(day.duration / 3600))
        let layout = blocks(items, in: day, step: step)
        let recent = items.last { $0.careID.map(recentlySaved.contains) == true }
        let morning = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: day.start) ?? day.start
        let sample = category == nil ? items.first { $0.isSample && $0.date >= morning && [.feeds, .diapers].contains($0.category) } : nil
        let focus = recent?.date ?? sample?.date ?? items.first?.date ?? (day.contains(.now) ? .now : morning)
        let hour = max(0, min(hours - 1, Int(focus.timeIntervalSince(day.start) / 3600)))
        return ScrollViewReader { proxy in
            ScrollView {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(0..<hours, id: \.self) { index in
                                HStack(alignment: .top, spacing: 5) {
                                    Text(day.start.addingTimeInterval(Double(index) * 3600), format: .dateTime.hour().minute())
                                        .font(CareTypography.caption2).frame(width: 58, alignment: .trailing)
                                    Rectangle().fill(.secondary.opacity(0.25)).frame(height: 1)
                                }.frame(height: step, alignment: .top).id(index)
                            }
                        }
                        ForEach(layout) { block in
                            let lane = max(1, geo.size.width - 66) / CGFloat(block.lanes)
                            Button { open(block.mark) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 3) {
                                        if block.mark.category == .reminders { Image(systemName: "bell") }
                                        Text(block.mark.title).font(CareTypography.captionBold).lineLimit(1)
                                    }
                                    HStack(spacing: 3) {
                                        Text(block.mark.date, format: .dateTime.hour().minute()).layoutPriority(1)
                                        if lane > 105 {
                                            if let end = block.mark.end { Text("– \(end, format: .dateTime.hour().minute())") }
                                            if !block.mark.detail.isEmpty { Text("· " + block.mark.detail) }
                                        }
                                    }.font(CareTypography.caption2).lineLimit(1)
                                }.padding(.horizontal, 6)
                                .frame(width: max(1, lane - 3), height: block.height, alignment: .leading)
                                .foregroundStyle(Color(red: 24/255, green: 46/255, blue: 39/255))
                                .background(block.mark.category.fill, in: .rect(cornerRadius: 5))
                                .overlay(alignment: .leading) { Rectangle().fill(block.mark.category.color).frame(width: 3) }
                            }.buttonStyle(.plain).accessibilityLabel(block.mark.label + " · " + CalendarTiming.relative(block.mark.date, to: now)).accessibilityIdentifier(block.mark.identifier)
                            .offset(x: 64 + lane * CGFloat(block.lane), y: block.top)
                        }
                        if now >= day.start && now < day.end {
                            let y = now.timeIntervalSince(day.start) / 3600 * step
                            ZStack(alignment: .topLeading) {
                                Rectangle().fill(nowInk).frame(height: 2)
                                    .padding(.leading, 64).offset(y: y)
                                clockBadge(now)
                                    .frame(width: 61, alignment: .trailing)
                                    .position(x: 30.5, y: max(10, min(geo.size.height - 10, y)))
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Current time \(now, format: .dateTime.hour().minute())")
                            .accessibilityIdentifier("calendarCurrentTime")
                            .allowsHitTesting(false)
                        }
                    }
                }.frame(height: day.duration / 3600 * step)
            }
            .accessibilityLabel("Hourly calendar")
            .task(id: "\(day.start)-\(compact)-\(category?.rawValue ?? "")-\(hour)-\(recent?.id ?? "")") {
                proxy.scrollTo(hour, anchor: .top)
            }
        }
    }

    private func weekGrid(_ items: [Mark], now: Date) -> some View {
        let monday = CalendarPeriod.week.interval(containing: date).start
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: monday) }
        return GeometryReader { viewport in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        if compact { Color.clear.frame(width: 48) }
                        ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                            if hour != 0 { Spacer(minLength: 0) }
                            Text(String(format: "%02d", hour)).font(CareTypography.caption2)
                        }
                    }.padding(.vertical, 5).accessibilityHidden(true)
                    ForEach(days, id: \.self) { day in
                        let interval = CalendarPeriod.day.interval(containing: day)
                        let events = items.filter { $0.overlaps(interval) }
                        let currentTime = now >= interval.start && now < interval.end ? now : nil
                        Divider()
                        if compact {
                            HStack(spacing: 8) {
                                Button {
                                    date = day
                                    period = .day
                                } label: {
                                    VStack {
                                        Text(day, format: .dateTime.weekday(.abbreviated)).font(CareTypography.captionBold)
                                        Text(day, format: .dateTime.day()).font(CareTypography.caption)
                                    }.frame(minWidth: 48, minHeight: 48)
                                }.accessibilityLabel("Open \(AppLocalization.date(day, .dateTime.weekday(.wide).month(.wide).day().year()))")
                                Button { eventListDay = day } label: {
                                    Color.clear
                                        .frame(height: 48)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .background {
                                    timeBar(events, day: interval, interactive: true, now: currentTime)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                                .accessibilityLabel("Events for \(AppLocalization.date(day, .dateTime.weekday(.wide).month(.wide).day().year()))")
                                .accessibilityValue([AppLocalization.text("\(events.count) events"), currentTime.map(currentTimeLabel)].compactMap { $0 }.joined(separator: " · "))
                                .accessibilityHint("Opens the event list for this day.")
                                .accessibilityIdentifier("compactDay-\(Calendar.current.component(.weekday, from: day))")
                            }.frame(minHeight: max(48, (viewport.size.height - 72) / 7))
                        } else {
                            Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                .font(CareTypography.headline).padding(.vertical, 5).accessibilityAddTraits(.isHeader)
                                .accessibilityValue(currentTime.map(currentTimeLabel) ?? "")
                            if events.isEmpty {
                                Text("No events").font(CareTypography.caption).foregroundStyle(.secondary)
                                    .padding(.bottom, 6)
                                if let currentTime {
                                    timeBar([], day: interval, interactive: false, now: currentTime).frame(height: 8)
                                }
                            }
                            ForEach(events) { item in
                                Button { open(item) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            if item.category == .reminders { Image(systemName: "bell") }
                                            Text(item.title + " · " + item.time + " · " + CalendarTiming.relative(item.date, to: now))
                                        }.font(CareTypography.footnote).multilineTextAlignment(.leading)
                                        Color.clear.frame(height: 8)
                                    }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .background(alignment: .bottom) {
                                    timeBar([item], day: interval, interactive: false, now: item.id == events.first?.id ? currentTime : nil)
                                        .frame(height: 8)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                                .accessibilityLabel(item.label + " · " + CalendarTiming.relative(item.date, to: now))
                                .accessibilityIdentifier(item.identifier)
                            }
                        }
                    }
                    if compact, !items.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { key }
                            VStack(alignment: .leading) { key }
                        }.padding(.vertical, 8)
                    }
                }.padding(.horizontal, 12)
            }.accessibilityLabel("Weekly calendar")
        }
    }

    @ViewBuilder private var key: some View {
        ForEach(CalendarCategory.allCases.filter { category == nil || category == $0 }, id: \.self) { item in
            HStack(spacing: 3) {
                Circle().fill(item.color).frame(width: 7, height: 7)
                Text(item.label).font(CareTypography.caption2)
            }
        }
    }

    @ViewBuilder private func weekMark(_ event: Mark) -> some View {
        if event.category == .reminders {
            Image(systemName: "bell.fill").resizable().scaledToFit().foregroundStyle(event.category.color)
        } else { Capsule().fill(event.category.color) }
    }

    private func markerRect(_ mark: Mark, day: DateInterval, size: CGSize) -> CGRect {
        let start = max(mark.date, day.start)
        let duration = min(mark.end ?? start, day.end).timeIntervalSince(start)
        let width = min(size.width, max(mark.category == .reminders ? 16 : 7, size.width * duration / day.duration))
        let x = min(size.width - width, size.width * start.timeIntervalSince(day.start) / day.duration)
        if mark.end != nil {
            return CGRect(x: x, y: size.height * 0.40, width: width, height: size.height * 0.22)
        }
        let lowerLane = mark.category == .diapers || mark.category == .handoffs
        return CGRect(x: x, y: lowerLane ? size.height * 0.56 : 0, width: width, height: size.height * 0.44)
    }

    private func currentTimeLabel(_ date: Date) -> String {
        AppLocalization.text("Current time \(AppLocalization.date(date, .dateTime.hour().minute()))")
    }

    private var nowInk: Color {
        appearance == .dark ? Color(red: 1, green: 0.76, blue: 0.68) : Color(red: 0.59, green: 0.24, blue: 0.14)
    }

    private func clockBadge(_ now: Date) -> some View {
        Text(now, format: .dateTime.hour().minute()).font(CareTypography.captionBold).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 4)
            .foregroundStyle(appearance == .dark ? .black : .white)
            .background(nowInk, in: .rect(cornerRadius: 4))
    }

    private func timeBar(_ events: [Mark], day: DateInterval, interactive: Bool, now: Date?) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let morning = Calendar.current.date(bySettingHour: 6, minute: 0, second: 0, of: day.start) ?? day.start
            let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: day.start) ?? day.end
            let morningX = width * morning.timeIntervalSince(day.start) / day.duration
            let eveningX = width * evening.timeIntervalSince(day.start) / day.duration
            let night = appearance == .dark ? Color.black.opacity(0.36) : Color.secondary.opacity(0.22)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.secondary.opacity(0.10))
                Rectangle().fill(night).frame(width: morningX)
                Rectangle().fill(night).frame(width: max(0, width - eveningX)).offset(x: eveningX)
                ForEach([morningX, width / 2, eveningX], id: \.self) { x in
                    Rectangle().fill(Color.secondary.opacity(0.35)).frame(width: 1).offset(x: x)
                }
                ForEach(events) { event in
                    let rect = markerRect(event, day: day, size: geo.size)
                    weekMark(event)
                        .frame(width: rect.width, height: interactive ? rect.height : geo.size.height)
                        .offset(x: rect.minX, y: interactive ? rect.midY - geo.size.height / 2 : 0)
                }

            }.clipShape(.rect(cornerRadius: interactive ? 6 : 3))
            .overlay(alignment: .topLeading) {
                if let now {
                    let x = max(1, min(width - 1, width * now.timeIntervalSince(day.start) / day.duration))
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(nowInk).frame(width: 2, height: geo.size.height).offset(x: x - 1)
                        if interactive {
                            clockBadge(now).frame(width: 64)
                                .position(x: max(32, min(width - 32, x)), y: 0)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }
}
