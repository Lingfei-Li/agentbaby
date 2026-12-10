import PhotosUI
import SwiftUI
import Vision

struct CaptureAttachment: View {
    let receive: (String) -> Void
    @State private var photo: PhotosPickerItem?
    @State private var showingFiles = false
    @State private var loading = false
    @State private var message: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading) {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose a photo", systemImage: "photo").frame(minHeight: 48)
            }
            Button { showingFiles = true } label: {
                Label("Choose a text file", systemImage: "doc").frame(minHeight: 48)
            }
            if loading { ProgressView("Reading attachment") }
            if let message { Text(message) }
        }
        .disabled(loading)
        .task(id: photo) {
            guard let photo else { return }
            loading = true
            defer { loading = false }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let note = try await Task.detached(priority: .userInitiated) {
                    let request = VNRecognizeTextRequest()
                    try VNImageRequestHandler(data: data).perform([request])
                    return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
                }.value
                try Task.checkCancellation()
                accept(note)
            } catch { message = "Couldn’t read this photo. You can type a note." }
        }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.plainText]) { result in
            guard case let .success(url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_000_000 else {
                    message = "Choose a text file under 1 MB."
                    return
                }
                accept(try String(contentsOf: url, encoding: .utf8))
            } catch { message = "Couldn’t read this file. You can type a note." }
        }
    }

    private func accept(_ note: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { message = "No text found. You can type a note." }
        else { receive(trimmed) }
    }
}
