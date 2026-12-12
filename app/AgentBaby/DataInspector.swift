#if DEBUG
import Foundation
#if os(iOS)
import SwiftUI
import UIKit
#endif

struct InspectorCollection: Sendable {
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

struct InspectorRecord: Sendable {
    enum Contents: Sendable {
        case json(@Sendable () throws -> Data)
        case photo(Data)
    }

    let title: LocalizedStringResource
    var subtitle: String?
    var date: Date?
    let contents: Contents

    init(_ title: LocalizedStringResource, subtitle: String? = nil, date: Date? = nil, value: some Encodable & Sendable) {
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

    nonisolated static func format(_ encode: @Sendable () throws -> Data) throws -> String {
        try HealthDiagnostics.begin(.inspector).measure(.inspectorFormat) {
            let data = try encode()
            guard data.count <= DebugActivity.maximumBytes else { return DebugActivity.LimitedPayload.omission }
            let value = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            return DebugActivity.pretty(value)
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
        subtitle = data.count.formatted(.byteCount(style: .file).locale(AppLocalization.locale))
        contents = .photo(data)
    }
}

#if os(iOS)
struct DataInspectorLinks: View {
    let store: CareStore
    let reset: () throws -> Void
    @Binding var cameraPaused: Bool
    @Binding var nightAppearance: Bool
    @Binding var showSuggestions: Bool
    @Binding var llmInferenceModel: AppPreference.LLMInferenceModel

    var body: some View {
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
                    Toggle("Camera paused", isOn: $cameraPaused)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("inspectorPreference-cameraPaused")
                    ThemePreferencePicker(forest: $nightAppearance)
                        .accessibilityIdentifier("inspectorPreference-nightAppearance")
                    Toggle("Show composer suggestions", isOn: $showSuggestions)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("inspectorPreference-showSuggestions")
                    InferenceModelPreferencePicker(model: $llmInferenceModel)
                        .accessibilityIdentifier("inspectorPreference-llm_inference_model")
                }
                .navigationTitle("App Preferences").modifier(ThemedPage())
                .developerCopyAll {
                    let camera = cameraPaused ? AppLocalization.text("On") : AppLocalization.text("Off")
                    let theme = nightAppearance ? AppLocalization.text("Forest") : AppLocalization.text("Dusk")
                    let suggestions = showSuggestions ? AppLocalization.text("On") : AppLocalization.text("Off")
                    return [AppLocalization.text("Camera paused: \(camera)"), AppLocalization.text("Theme: \(theme)"),
                            AppLocalization.text("Show composer suggestions: \(suggestions)"),
                            AppLocalization.text("LLM inference model: \(AppLocalization.text(llmInferenceModel.label))")].joined(separator: "\n")
                }
            }
            .frame(minHeight: 48)
        }
    }

    private func storeLabel(_ title: LocalizedStringResource, file: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(CareTypography.headline)
            Text(file).font(CareTypography.footnote).foregroundStyle(.secondary)
        }.frame(minHeight: 48)
    }
}

#endif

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

#if os(iOS)
private struct FileStorageInspector: View {
    let store: CareStore
    @State private var databaseSnapshot: DatabaseSnapshot?
    @State private var exportFailed = false

    var body: some View {
        InspectorReader(load: {
            let directory = store.inspectorDirectory
            return try await Task.detached(priority: .utility) {
                try (InspectorFile.list(in: directory), InspectorFile.bundled())
            }.value
        }) { files in
            List {
                Section {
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
                        } else if file.path == CareStore.databaseFilename {
                            Button(action: exportDatabase) {
                                fileLabel(file, showsExport: true)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Save a copy to Files")
                            .accessibilityIdentifier("inspectorStoredFile-\(file.id)")
                        } else {
                            fileLabel(file).accessibilityIdentifier("inspectorStoredFile-\(file.id)")
                        }
                    }
                } header: {
                    if files.0.isEmpty {
                        Text("On this device")
                    } else {
                        DeveloperCopySectionHeader(title: "On this device", identifier: "developerCopyStoredFiles") { fileList(files.0) }
                    }
                }
                Section {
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
                } header: {
                    if files.1.isEmpty {
                        Text("Pre-installed")
                    } else {
                        DeveloperCopySectionHeader(title: "Pre-installed", identifier: "developerCopyBundledFiles") { fileList(files.1) }
                    }
                }
            }
            .developerCopyAll(disabled: files.0.isEmpty && files.1.isEmpty) {
                DeveloperTextSection.document([
                    .init(title: AppLocalization.text("On this device"), text: fileList(files.0)),
                    .init(title: AppLocalization.text("Pre-installed"), text: fileList(files.1))
                ])
            }
        }
        .navigationTitle("File storage").modifier(ThemedPage())
        .sheet(item: $databaseSnapshot) { snapshot in
            DatabaseFileExporter(file: snapshot.file) { databaseSnapshot = nil }
        }
        .alert("Couldn’t export the database", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func exportDatabase() {
        guard databaseSnapshot == nil else { return }
        do {
            databaseSnapshot = DatabaseSnapshot(file: try store.prepareDatabaseExport())
        } catch {
            exportFailed = true
        }
    }

    private func fileList(_ files: [InspectorFile]) -> String {
        files.map { file in
            guard let size = file.size else { return file.path }
            return "\(file.path)\t\(size.formatted(.byteCount(style: .file).locale(AppLocalization.locale)))"
        }.joined(separator: "\n")
    }

    private func fileLabel(_ file: InspectorFile, titled title: LocalizedStringResource? = nil, showsExport: Bool = false) -> some View {
        LabeledContent {
            if showsExport {
                HStack(alignment: .center, spacing: 12) {
                    fileSize(file)
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.primary)
                        .frame(minWidth: 24)
                        .accessibilityHidden(true)
                }
            } else {
                fileSize(file)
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

    @ViewBuilder private func fileSize(_ file: InspectorFile) -> some View {
        if let size = file.size {
            Text(size.formatted(.byteCount(style: .file).locale(AppLocalization.locale))).foregroundStyle(.secondary)
        }
    }
}

private final class DatabaseSnapshot: Identifiable {
    let file: URL

    init(file: URL) { self.file = file }

    deinit {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}

private struct DatabaseFileExporter: UIViewControllerRepresentable {
    let file: URL
    let finish: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let finish: () -> Void

        init(finish: @escaping () -> Void) { self.finish = finish }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish() }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish()
        }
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
                            Text(collection.records.count.formatted(.number.locale(AppLocalization.locale)))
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
            .developerCopyAll(disabled: collections.isEmpty) {
                collections.map { "\(AppLocalization.text($0.title))\t\($0.records.count.formatted(.number.locale(AppLocalization.locale)))" }.joined(separator: "\n")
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
    let load: () async throws -> Value
    var reload: UUID? = nil
    @State private var attempt = UUID()
    @ViewBuilder let content: (Value) -> Content
    @State private var result: Result<Value, Error>?

    var body: some View {
        Group {
            switch result {
            case let .success(value):
                content(value)
            case let .failure(error):
                ContentUnavailableView {
                    Label("Couldn’t read this store", systemImage: "exclamationmark.triangle")
                } description: {
                    VStack {
                        Text("The saved data may be unavailable or damaged.")
                        Text(verbatim: CareDatabase.diagnosticFailure(error).label)
                            .accessibilityIdentifier("inspectorFailureCode")
                    }
                } actions: {
                    Button("Try again") { attempt = UUID() }.frame(minHeight: 48)
                }
            case nil:
                ProgressView()
            }
        }.task(id: [reload, attempt]) {
            do {
                let value = try await load()
                if !Task.isCancelled { result = .success(value) }
            } catch {
                if !Task.isCancelled { result = .failure(error) }
            }
        }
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
                .developerCopyAll {
                    collection.records.map { record in
                        [AppLocalization.text(record.title), record.subtitle,
                         record.date?.formatted(.iso8601)].compactMap { $0 }.joined(separator: " · ")
                    }.joined(separator: "\n")
                }
            }
        }.navigationTitle(Text(collection.title)).modifier(ThemedPage())
    }
}

private struct InspectorRecordDetail: View {
    let record: InspectorRecord
    @State private var json: String?
    @State private var formatFailed = false

    var body: some View {
        Group {
            switch record.contents {
            case let .json(encode):
                Group {
                    if let json {
                        DeveloperTextDetail(text: json, identifier: "inspectorRecordData")
                    } else if formatFailed {
                        unavailable
                    } else {
                        ProgressView()
                    }
                }.task {
                    let worker = Task.detached(priority: .utility) {
                        try InspectorRecord.format(encode)
                    }
                    do {
                        let value = try await worker.value
                        if !Task.isCancelled { json = value }
                    } catch {
                        if !Task.isCancelled { formatFailed = true }
                    }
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
#endif
