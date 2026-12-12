#if DEBUG
import SwiftUI

struct DebugActivityView: View {
    let activity = DebugActivity.shared

    var body: some View {
        List {
            if activity.entries.isEmpty {
                ContentUnavailableView("No API or storage entries yet", systemImage: "clock.arrow.circlepath")
            }
            ForEach(activity.entries) { entry in
                NavigationLink {
                    ScrollView {
                        Text(entry.payload)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }.navigationTitle(entry.category).modifier(ThemedPage())
                } label: {
                    VStack(alignment: .leading) {
                        Text(entry.title)
                        Text("\(entry.category) · \(entry.date.formatted(date: .omitted, time: .standard))")
                            .font(CareTypography.caption).foregroundStyle(.secondary)
                    }.frame(minHeight: 48)
                }
            }
        }
        .navigationTitle("API & Storage Log").modifier(ThemedPage())
        .toolbar { Button("Clear") { activity.clear() }.disabled(activity.entries.isEmpty) }
    }
}
#endif
