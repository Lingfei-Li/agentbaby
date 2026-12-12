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
    let reset: () throws -> Void
    @AppStorage(AppPreference.llmInferenceModel) private var llmInferenceModel = AppPreference.LLMInferenceModel.localSmolLM2

    var body: some View {
        List {
            Section {
                NavigationLink {
                    CareLedgerInspector(store: store, reset: reset)
                } label: {
                    storeLabel("Database", file: LocalizedStringResource(stringLiteral: CareStore.databaseFilename))
                }
                NavigationLink {
                    FileStorageInspector(store: store)
                } label: {
                    storeLabel("File storage", file: "On-device and pre-installed files")
                }
                NavigationLink("App Preferences") {
                    List {
                        ForEach(AppPreference.allCases, id: \.self) { InspectorPreferenceRow(preference: $0) }
                        LabeledContent("LLM inference model") {
                            Text(llmInferenceModel.label).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("LLM inference model")
                        .accessibilityValue(Text(llmInferenceModel.label))
                        .accessibilityIdentifier("inspectorPreference-\(AppPreference.llmInferenceModel)")
                    }
                    .navigationTitle("App Preferences").modifier(ThemedPage())
                }
                .frame(minHeight: 48)
            }
        }
        .navigationTitle("Data Inspector").modifier(ThemedPage())
    }

    private func storeLabel(_ title: LocalizedStringResource, file: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(CareTypography.headline)
            Text(file).font(CareTypography.footnote).foregroundStyle(.secondary)
        }.frame(minHeight: 48)
    }
}

private struct InspectorPreferenceRow: View {
    let preference: AppPreference
    @AppStorage private var enabled: Bool

    init(preference: AppPreference) {
        self.preference = preference
        _enabled = AppStorage(wrappedValue: preference.defaultValue, preference.rawValue)
    }

    var body: some View {
        let value = preference.inspectorValue(enabled: enabled)
        LabeledContent {
            Text(value).foregroundStyle(.secondary)
        } label: {
            Text(preference.inspectorLabel)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(preference.inspectorLabel))
        .accessibilityValue(Text(value))
        .accessibilityIdentifier("inspectorPreference-\(preference.rawValue)")
    }
}

private extension AppPreference {
    var inspectorLabel: LocalizedStringResource {
        switch self {
        case .cameraPaused: "Camera paused"
        case .nightAppearance: "Theme"
        case .showSuggestions: "Show composer suggestions"
        }
    }

    func inspectorValue(enabled: Bool) -> LocalizedStringResource {
        if self == .nightAppearance { return enabled ? "Forest" : "Dusk" }
        return enabled ? "On" : "Off"
    }
}

struct InspectorFile: Identifiable {
    let url: URL
    let path: String
    let size: Int?

    var id: String { path }

    var isPhotoArchive: Bool {
        let name = url.deletingPathExtension().lastPathComponent
        return url.pathExtension == "plist" && name.hasPrefix("photos-")
            && UUID(uuidString: String(name.dropFirst("photos-".count))) != nil
    }

    static func list(in root: URL, excluding names: Set<String> = []) throws -> [Self] {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        var enumerationError: Error?
        guard let files = manager.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                             options: [.skipsHiddenFiles], errorHandler: { _, error in
            enumerationError = error
            return false
        }) else { throw CocoaError(.fileReadUnknown) }
        var result: [Self] = []
        let rootDepth = root.pathComponents.count
        for case let url as URL in files {
            let components = url.pathComponents.dropFirst(rootDepth)
            if let top = components.first, names.contains(top) {
                files.skipDescendants()
                continue
            }
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                files.skipDescendants()
                continue
            }
            if values.isRegularFile == true {
                result.append(Self(url: url, path: components.joined(separator: "/"), size: values.fileSize))
            }
        }
        if let enumerationError { throw enumerationError }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    static func bundled() throws -> [Self] {
        guard let root = Bundle.main.resourceURL else { return [] }
        let executable = Bundle.main.executableURL?.lastPathComponent ?? ""
        return try list(in: root, excluding: [
            executable, executable + ".debug.dylib", "__preview.dylib", "Info.plist",
            "_CodeSignature", "embedded.mobileprovision", "PkgInfo", "Frameworks", "PlugIns", "Watch"
        ])
    }
}

private struct FileStorageInspector: View {
    let store: CareStore

    var body: some View {
        InspectorReader(load: { try (store.inspectStoredFiles(), InspectorFile.bundled()) }) { files in
            List {
                Section("On this device") {
                    if files.0.isEmpty {
                        Text("No files stored yet.").foregroundStyle(.secondary)
                    }
                    ForEach(files.0) { file in
                        if file.isPhotoArchive {
                            NavigationLink {
                                InspectorCollectionReader(title: "Profile photos", load: { try store.inspectPhotos(file) })
                            } label: {
                                fileLabel(file, titled: "Profile photos")
                            }.accessibilityIdentifier("inspectorPhotoArchive")
                        } else {
                            fileLabel(file).accessibilityIdentifier("inspectorStoredFile-\(file.id)")
                        }
                    }
                }
                Section("Pre-installed") {
                    ForEach(files.1) { file in
                        if file.path == "sample-care-week.json" {
                            NavigationLink {
                                InspectorCollectionReader(title: "Sample data", load: store.inspectSampleFile)
                            } label: {
                                fileLabel(file)
                            }
                            .accessibilityIdentifier("inspectorBundleFile-\(file.id)")
                        } else {
                            fileLabel(file).accessibilityIdentifier("inspectorBundleFile-\(file.id)")
                        }
                    }
                }
            }
        }.navigationTitle("File storage").modifier(ThemedPage())
    }

    private func fileLabel(_ file: InspectorFile, titled title: LocalizedStringResource? = nil) -> some View {
        LabeledContent {
            if let size = file.size {
                Text(size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if let title { Text(title) }
                Text(verbatim: file.path)
                    .foregroundStyle(title == nil ? .primary : .secondary)
            }
        }
        .frame(minHeight: 48)
    }
}

private struct CareLedgerInspector: View {
    let store: CareStore
    let reset: () throws -> Void
    @State private var reload = UUID()

    var body: some View {
        InspectorReader(load: store.inspectLedger, reload: reload) { collections in
            List {
                ForEach(collections.indices, id: \.self) { index in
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
                Section {
                    SampleDataResetButton {
                        try reset()
                        reload = UUID()
                    }
                }
            }
        }.navigationTitle("Database").modifier(ThemedPage())
    }
}

private struct InspectorCollectionReader: View {
    let title: LocalizedStringResource
    let load: () throws -> InspectorCollection

    var body: some View {
        InspectorReader(load: load) { InspectorPage(collection: $0) }
            .navigationTitle(Text(title)).modifier(ThemedPage())
    }
}

private struct InspectorReader<Value, Content: View>: View {
    let load: () throws -> Value
    var reload: UUID? = nil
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
        }.task(id: reload) { read() }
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
        }.navigationTitle(Text(collection.title)).modifier(ThemedPage())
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
        }.navigationTitle(Text(record.title)).modifier(ThemedPage())
    }

    private var unavailable: some View {
        ContentUnavailableView("Couldn’t read this record", systemImage: "exclamationmark.triangle")
    }
}
#endif
