import SwiftUI

struct SettingsVersionFooter: View {
    private static let revision: (commit: String, timestamp: String)? = {
        guard let url = Bundle.main.url(forResource: "GitCommit", withExtension: "txt"),
              let metadata = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = metadata.split(whereSeparator: \.isNewline)
        guard lines.count == 2,
              let timestamp = lines[1].wholeMatch(of: #/(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2}):\d{2}([+-]\d{2}:\d{2}|Z)/#)
        else { return nil }
        return (String(lines[0]), "\(timestamp.1) \(timestamp.2) \(timestamp.3)")
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let revision = Self.revision {
                Text("App Ver. \(String(revision.commit.prefix(7)))")
                    .accessibilityIdentifier("settingsAppVersion")
                Text(revision.timestamp)
                    .accessibilityIdentifier("settingsCommitTimestamp")
            } else {
                Text("App Ver. Unavailable")
                    .accessibilityIdentifier("settingsAppVersion")
            }
        }
        .font(CareTypography.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .textCase(nil)
    }
}
