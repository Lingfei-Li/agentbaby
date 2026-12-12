#if DEBUG
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct DeveloperCopyButton: View {
    let title: LocalizedStringResource
    var identifier = "developerCopy"
    var section: String?
    let text: () -> String
    @State private var copied = false

    var body: some View {
        Button {
            let value = text()
            guard !value.isEmpty else { return }
            UIPasteboard.general.setItems([[UTType.plainText.identifier: value]], options: [.localOnly: true])
            copied = true
        } label: {
            Label(copied ? AppLocalization.text("Copied") : AppLocalization.text(title),
                  systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(identifier)
        .task(id: copied) {
            guard copied else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                copied = false
            } catch {}
        }
    }

    private var accessibilityLabel: String {
        if copied { return AppLocalization.text("Copied") }
        if let section { return AppLocalization.text("Copy \(section)") }
        return AppLocalization.text(title)
    }
}

struct DeveloperCopySectionHeader: View {
    let title: LocalizedStringResource
    let identifier: String
    let text: () -> String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            DeveloperCopyButton(title: "Copy", identifier: identifier, section: AppLocalization.text(title), text: text)
                .buttonStyle(.borderless)
                .textCase(nil)
        }
    }
}

struct DeveloperTextDetail: View {
    let text: String
    var sections: [DeveloperTextSection]? = nil
    var identifier = "developerTextPayload"

    var body: some View {
        ScrollView {
            Text(verbatim: text)
                .font(CareTypography.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .accessibilityIdentifier(identifier)
        }
        .developerCopyAll { text }
        .toolbar {
            let items = sections ?? DeveloperTextSection.jsonSections(in: text)
            if items.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Copy section", systemImage: "list.bullet") {
                        ForEach(items.indices, id: \.self) { index in
                            let item = items[index]
                            DeveloperCopyButton(title: "Copy \(item.title)", identifier: "developerCopyPayloadSection-\(index)") {
                                item.text
                            }
                        }
                    }
                    .accessibilityIdentifier("developerCopyPayloadSections")
                }
            }
        }
    }
}

extension View {
    func developerCopyAll(disabled: Bool = false, text: @escaping () -> String) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DeveloperCopyButton(title: "Copy all", identifier: "developerCopyAll", text: text)
                    .disabled(disabled)
            }
        }
    }
}
#endif
