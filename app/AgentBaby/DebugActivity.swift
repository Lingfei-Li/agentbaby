#if DEBUG
import SwiftUI

struct DebugActivityView: View {
    private struct Row: Identifiable {
        let id: UUID
        let date: Date
        let category: DebugActivity.Category
        let level: DebugActivity.Level
        let title: String
        var sections: [DeveloperTextSection]? = nil
        let details: () -> String
    }

    private let activity = DebugActivity.shared
    private let traces = PipTraceLog.shared
    @State private var level: DebugActivity.Level?
    @State private var category: DebugActivity.Category?

    private var rows: [Row] {
        let events = activity.entries.map { entry in
            Row(id: entry.id, date: entry.date, category: entry.category, level: entry.level, title: entry.category == .api ? entry.title : AppLocalization.catalogText(entry.title),
                sections: entry.sections) {
                entry.payload
            }
        }
        let model = traces.entries.map { entry in
            Row(id: entry.id, date: entry.date, category: .llm, level: entry.outcome.level,
                title: "\(entry.displaySource) · \(entry.outcome.displayLabel)") {
                entry.json
            }
        }
        return (events + model).sorted { $0.date > $1.date }
    }

    var body: some View {
        let allRows = rows
        let filtered = allRows.filter { (level == nil || $0.level == level) && (category == nil || $0.category == category) }

        List {
            Section {
                Picker("Level", selection: $level) {
                    Text("All levels").tag(nil as DebugActivity.Level?)
                    ForEach(DebugActivity.Level.allCases, id: \.self) { option in
                        Text(AppLocalization.catalogText(option.rawValue)).tag(Optional(option))
                    }
                }
                .accessibilityIdentifier("developerLogLevel")
                Picker("Category", selection: $category) {
                    Text("All categories").tag(nil as DebugActivity.Category?)
                    ForEach(DebugActivity.Category.allCases, id: \.self) { option in
                        Text(AppLocalization.catalogText(option.rawValue)).tag(Optional(option))
                    }
                }
                .accessibilityIdentifier("developerLogCategory")
            }
            .pickerStyle(.menu)

            if filtered.isEmpty {
                if allRows.isEmpty {
                    ContentUnavailableView("No log entries yet", systemImage: "clock.arrow.circlepath")
                } else {
                    ContentUnavailableView("No matching entries", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            ForEach(filtered) { row in
                NavigationLink {
                    DeveloperTextDetail(text: row.details(), sections: row.sections)
                    .navigationTitle(AppLocalization.catalogText(row.category.rawValue))
                    .modifier(ThemedPage())
                } label: {
                    VStack(alignment: .leading) {
                        Text(row.title)
                        Text("\(AppLocalization.catalogText(row.level.rawValue)) · \(AppLocalization.catalogText(row.category.rawValue)) · \(AppLocalization.date(row.date, .dateTime.hour().minute().second()))")
                            .font(CareTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 48)
                }
            }
        }
        .navigationTitle("Developer Log")
        .modifier(ThemedPage())
        .developerCopyAll(disabled: filtered.isEmpty) {
            DeveloperTextSection.document(filtered.map { row in
                let date = row.date.formatted(.iso8601)
                return DeveloperTextSection(title: "\(date) · \(AppLocalization.catalogText(row.level.rawValue)) · \(AppLocalization.catalogText(row.category.rawValue)) · \(row.title)",
                                            text: row.details())
            })
        }
        .toolbar {
            Button("Clear") {
                activity.clear()
                traces.clear()
            }
            .disabled(allRows.isEmpty)
        }
    }
}
#endif
