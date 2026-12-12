import Foundation

struct PipCapabilityCatalog: Sendable {
    struct Example: Decodable, Sendable {
        let message: String
        let action: String
        let result: String?
    }

    struct Capability: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let description: String
        let examples: [Example]?
        let readOnly: Bool?
    }

    static let caregivingContext = """
    Log only reported completed care. Questions, plans, negation and reminders do not mean care happened.
    Preserve offered and consumed milk separately. An offer alone is not intake. Keep stated units and leave unknowns unknown.
    Nursing minutes and side describe direct nursing. If a prompt could describe a bottle or nursing, ask which.
    Distinguish duration from minutes ago, and a dry check from a diaper change. A correction updates the identified entry.
    A reminder records a requested task and time. It is not a feed, timer, or notification permission.
    Use a lookup for saved facts. Use app help for how to use Chat or confirm drafts. Care advice requires approved guidance.
    """

    let tools: [Capability]
    let skills: [Capability]

    static let bundled: PipCapabilityCatalog? = {
        func load(_ resource: String) throws -> [Capability] {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode([Capability].self, from: Data(contentsOf: url))
        }
        return try? Self(tools: load("pip-tools"), skills: load("pip-skills"))
    }()

    var routedActions: [String] {
        let ids = Set(tools.map(\.id) + skills.map(\.id))
        return Self.implementedActions.filter { ids.contains($0) }
    }

    var examples: [Example] {
        let actions = Set(routedActions)
        return skills.flatMap { $0.examples ?? [] }.filter { actions.contains($0.action) }
    }

    func routingExamples(for text: String) -> [Example] {
        let ignored: Set<Substring> = ["the", "her", "his", "she", "was", "baby", "from", "for", "and", "that", "did", "but"]
        func words(_ text: String) -> Set<Substring> {
            let words: [Substring] = text.lowercased().split { !$0.isLetter }.filter { $0.count > 2 }
            return Set(words).subtracting(ignored)
        }
        let query = words(text)
        // A weak word match should not add a care workflow to unrelated conversation.
        var best: [Example] = []
        var highest = 0.30
        let actions = Set(routedActions)
        for skill in skills {
            let candidates = (skill.examples ?? []).filter { actions.contains($0.action) }
            for example in candidates {
                let tokens = words(example.message)
                let overlap = query.intersection(tokens).count
                guard overlap > 0 else { continue }
                let score = Double(overlap) / Double(query.union(tokens).count)
                if score > highest {
                    highest = score
                    best = candidates
                }
            }
        }
        return best
    }

    static var implementedActions: [String] {
        ["message", "logMultiple", "correct", "clarify"]
            + CareKind.allCases.map { "log" + $0.rawValue.capitalized }.sorted()
            + PipLookup.allCases.map(\.rawValue)
    }
}

#if DEBUG
import SwiftUI

struct PipCapabilityCatalogView: View {
    enum Kind {
        case tools, skills

        var title: LocalizedStringResource { self == .tools ? "Tools" : "Skills" }
    }

    let kind: Kind

    private var entries: [PipCapabilityCatalog.Capability] {
        guard let catalog = PipCapabilityCatalog.bundled else { return [] }
        return kind == .tools ? catalog.tools : catalog.skills
    }

    var body: some View {
        List {
            if let catalog = PipCapabilityCatalog.bundled {
                ForEach(entries) { entry in
                    NavigationLink {
                        PipCapabilityDetailView(
                            capability: entry,
                            kind: kind,
                            examples: entry.examples ?? catalog.examples.filter { $0.action == entry.id }
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.name).font(CareTypography.headline)
                            Text(entry.id).font(.system(.caption, design: .monospaced))
                            Text(entry.description).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .frame(minHeight: 48)
                    }
                    .accessibilityIdentifier("pipCapability-\(entry.id)")
                }
            } else {
                ContentUnavailableView("Catalog unavailable", systemImage: "exclamationmark.triangle")
            }
        }
        .navigationTitle(Text(kind.title)).modifier(ThemedPage())
        .developerCopyAll(disabled: entries.isEmpty) {
            DeveloperTextSection.document(entries.map { .init(title: $0.name, text: "\($0.id)\n\($0.description)") })
        }
    }
}

private struct PipCapabilityDetailView: View {
    let capability: PipCapabilityCatalog.Capability
    let kind: PipCapabilityCatalogView.Kind
    let examples: [PipCapabilityCatalog.Example]

    private var operation: LocalizedStringResource {
        capability.readOnly == true || PipLookup(rawValue: capability.id) != nil ? "Read-only" : "Care action"
    }

    private var detailsText: String {
        var lines = [capability.name, capability.description, String(localized: "Identifier: \(capability.id)")]
        if kind == .tools { lines.append(String(localized: "Operation: \(String(localized: operation))")) }
        return lines.joined(separator: "\n")
    }

    private var examplesText: String {
        examples.map { example in
            var lines = [example.message, String(localized: "Action: \(example.action)")]
            if let result = example.result { lines.append(String(localized: "Expected result") + "\n" + result) }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    var body: some View {
        List {
            Section {
                Text(capability.description)
                LabeledContent("Identifier") {
                    Text(capability.id).font(.system(.body, design: .monospaced))
                }
                if kind == .tools {
                    LabeledContent("Operation") { Text(operation) }
                }
            } header: {
                DeveloperCopySectionHeader(title: "Details", identifier: "developerCopyCapabilityDetails") { detailsText }
            }
            if !examples.isEmpty {
                Section {
                    ForEach(examples.indices, id: \.self) { index in
                        let example = examples[index]
                        VStack(alignment: .leading, spacing: 8) {
                            Text(example.message).font(CareTypography.headline)
                            LabeledContent("Action") {
                                Text(example.action).font(.system(.footnote, design: .monospaced))
                            }
                            if let result = example.result {
                                Text("Expected result").font(CareTypography.captionBold)
                                Text(result).font(.system(.footnote, design: .monospaced))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    DeveloperCopySectionHeader(title: "Examples", identifier: "developerCopyCapabilityExamples") { examplesText }
                }
            }
        }
        .textSelection(.enabled)
        .navigationTitle(capability.name)
        .modifier(ThemedPage())
        .developerCopyAll {
            var sections = [DeveloperTextSection(title: String(localized: "Details"), text: detailsText)]
            if !examples.isEmpty { sections.append(.init(title: String(localized: "Examples"), text: examplesText)) }
            return DeveloperTextSection.document(sections)
        }
    }
}
#endif
