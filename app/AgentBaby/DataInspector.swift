#if DEBUG
import SwiftUI

struct InspectorCollection {
    let title: LocalizedStringResource
    let records: [InspectorRecord]

    init(_ title: LocalizedStringResource, records: [InspectorRecord]) {
        self.title = title
        self.records = records.enumerated().sorted { first, second in
            let a = first.element.date ?? .distantPast
            let b = second.element.date ?? .distantPast
            return a == b ? first.offset < second.offset : a > b
        }.map(\.element)
    }

    static func preferences() -> Self {
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
        let keys: [(String, LocalizedStringResource)] = [
            ("cameraPaused", "Camera paused"),
            ("nightAppearance", "Night appearance"),
            ("showSuggestions", "Proactive suggestions")
        ]
        let records = keys.compactMap { key, title in
            (domain[key] as? Bool).map { InspectorRecord(title, subtitle: key, value: $0) }
        }
        return InspectorCollection("App preferences", records: records)
    }
}

struct InspectorRecord {
    enum Contents {
        case json(() throws -> Data)
        case photo(Data)
    }

    let title: LocalizedStringResource
    var subtitle: String?
    var date: Date?
    let contents: Contents

    init(_ title: LocalizedStringResource, subtitle: String? = nil, date: Date? = nil, value: some Encodable) {
        self.title = title
        self.subtitle = subtitle
        self.date = date
        contents = .json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(value)
        }
    }

    init(care: CareEntry) {
        self.init(care.kind.label, date: care.date, value: care)
    }

    init(reminder: AgreedCheckIn) {
        self.init("Reminder", subtitle: reminder.title, date: reminder.due, value: reminder)
    }

    init(handoff: HandoffSnapshot) {
        self.init("Handoff", subtitle: handoff.author, date: handoff.date, value: handoff)
    }

    init(photoNumber: Int, data: Data) {
        title = "Photo \(photoNumber)"
        subtitle = data.count.formatted(.byteCount(style: .file))
        contents = .photo(data)
    }
}

struct DataInspector: View {
    let store: CareStore

    var body: some View {
        List {
            Section {
                NavigationLink {
                    CareLedgerInspector(store: store)
                } label: {
                    storeLabel("Care ledger", file: "records.json")
                }
                NavigationLink {
                    InspectorCollectionReader(title: "Profile photos", load: store.inspectPhotos)
                } label: {
                    storeLabel("Profile photos", file: "Protected photo file")
                }
                NavigationLink {
                    InspectorCollectionReader(title: "App preferences", load: InspectorCollection.preferences)
                } label: {
                    storeLabel("App preferences", file: "UserDefaults")
                }
            } footer: {
                Text("Read-only data stored on this device.")
            }
        }
        .navigationTitle("Data Inspector")
    }

    private func storeLabel(_ title: LocalizedStringResource, file: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(CareTypography.headline)
            Text(file).font(CareTypography.footnote).foregroundStyle(.secondary)
        }.frame(minHeight: 48)
    }
}

private struct CareLedgerInspector: View {
    let store: CareStore

    var body: some View {
        InspectorReader(load: store.inspectLedger) { collections in
            List(collections.indices, id: \.self) { index in
                let collection = collections[index]
                NavigationLink {
                    InspectorPage(collection: collection)
                } label: {
                    LabeledContent {
                        Text(collection.records.count.formatted())
                    } label: {
                        Text(collection.title)
                    }.frame(minHeight: 48)
                }
            }
        }.navigationTitle("Care ledger")
    }
}

private struct InspectorCollectionReader: View {
    let title: LocalizedStringResource
    let load: () throws -> InspectorCollection

    var body: some View {
        InspectorReader(load: load) { InspectorPage(collection: $0) }
            .navigationTitle(Text(title))
    }
}

private struct InspectorReader<Value, Content: View>: View {
    let load: () throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var result: Result<Value, Error>?

    var body: some View {
        Group {
            switch result {
            case let .success(value):
                content(value)
            case .failure:
                ContentUnavailableView {
                    Label("Couldn’t read this store", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("The saved data may be unavailable or damaged.")
                } actions: {
                    Button("Try again", action: read).frame(minHeight: 48)
                }
            case nil:
                ProgressView()
            }
        }.task { if result == nil { read() } }
    }

    private func read() {
        result = Result(catching: load)
    }
}

private struct InspectorPage: View {
    let collection: InspectorCollection
    @State private var page = 0
    private let pageSize = 20

    private var numberOfPages: Int { (collection.records.count + pageSize - 1) / pageSize }

    var body: some View {
        Group {
            if collection.records.isEmpty {
                ContentUnavailableView("No records", systemImage: "tray", description: Text("This store has no entries yet."))
            } else {
                List {
                    if numberOfPages > 1 {
                        Section {
                            Text("Page \(page + 1) of \(numberOfPages)").accessibilityIdentifier("inspectorPageNumber")
                            HStack {
                                Button("Previous") { page -= 1 }.disabled(page == 0)
                                Spacer()
                                Button("Next") { page += 1 }.disabled(page == numberOfPages - 1)
                            }
                            .buttonStyle(.borderless)
                            .frame(minHeight: 48)
                        }
                    }
                    let start = page * pageSize
                    let end = min(start + pageSize, collection.records.count)
                    ForEach(start..<end, id: \.self) { index in
                        let record = collection.records[index]
                        NavigationLink {
                            InspectorRecordDetail(record: record)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.title)
                                if let subtitle = record.subtitle { Text(subtitle).foregroundStyle(.secondary) }
                                if let date = record.date {
                                    Text(date, format: .dateTime.year().month().day().hour().minute())
                                        .foregroundStyle(.secondary)
                                }
                            }.frame(minHeight: 48)
                        }.accessibilityIdentifier("inspectorRecord-\(index)")
                    }
                }
            }
        }.navigationTitle(Text(collection.title))
    }
}

private struct InspectorRecordDetail: View {
    let record: InspectorRecord

    var body: some View {
        Group {
            switch record.contents {
            case let .json(encode):
                if let data = try? encode() {
                    ScrollView {
                        Text((try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)).map { DebugActivity.pretty($0) } ?? String(decoding: data, as: UTF8.self))
                            .font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .accessibilityIdentifier("inspectorRecordData")
                    }
                } else {
                    unavailable
                }
            case let .photo(data):
                if let image = UIImage(data: data) {
                    ScrollView {
                        Image(uiImage: image).resizable().scaledToFit().padding()
                            .accessibilityLabel(Text(record.title))
                    }
                } else {
                    unavailable
                }
            }
        }.navigationTitle(Text(record.title))
    }

    private var unavailable: some View {
        ContentUnavailableView("Couldn’t read this record", systemImage: "exclamationmark.triangle")
    }
}
#endif
