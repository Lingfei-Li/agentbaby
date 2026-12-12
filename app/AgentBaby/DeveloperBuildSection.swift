#if DEBUG
import SwiftUI

struct DeveloperBuildSection: View {
    private static let revision: (commit: String, timestamp: String)? = {
        guard let url = Bundle.main.url(forResource: "GitCommit", withExtension: "txt"),
              let metadata = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = metadata.split(whereSeparator: \.isNewline)
        guard lines.count == 2 else { return nil }
        return (String(lines[0]), String(lines[1]))
    }()

    var body: some View {
        Section("Build") {
            field("Git commit", value: Self.revision?.commit, identifier: "installedGitCommit")
            field("Commit timestamp", value: Self.revision?.timestamp, identifier: "installedGitCommitTimestamp")
        }
    }

    private func field(_ title: LocalizedStringKey, value: String?, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(value ?? String(localized: "Unavailable"))
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 48)
    }
}
#endif
