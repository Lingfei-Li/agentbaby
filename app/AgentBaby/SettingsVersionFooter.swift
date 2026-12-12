import SwiftUI

struct SettingsVersionFooter: View {
    private static let revision: (commit: String, timestamp: String, branch: String?)? = {
        guard let url = Bundle.main.url(forResource: "GitCommit", withExtension: "txt"),
              let metadata = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = metadata.split(whereSeparator: \.isNewline)
        guard lines.count >= 2,
              let timestamp = lines[1].wholeMatch(of: #/(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2}):\d{2}([+-]\d{2}:\d{2}|Z)/#)
        else { return nil }
        let branch = lines.dropFirst(2).first.map { String($0) }
        return (String(lines[0]), "\(timestamp.1) \(timestamp.2) \(timestamp.3)", branch)
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let revision = Self.revision {
                let commit = String(revision.commit.prefix(7))
                let version = if let branch = revision.branch {
                    AppLocalization.text("App Ver. \(commit) · \(branch == "HEAD" ? AppLocalization.text("Detached HEAD") : branch)")
                } else {
                    AppLocalization.text("App Ver. \(commit)")
                }
                Text(version)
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
