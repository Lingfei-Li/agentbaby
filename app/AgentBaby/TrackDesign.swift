import PhotosUI
import SwiftUI
import ImageIO

struct PipIdentity: View {
    let name: String
    let listening: Bool
    var tight = false

    var body: some View {
        let artworkSize = listening ? CGSize(width: 70, height: 56) : CGSize(width: tight ? 48 : 58, height: tight ? 48 : 58)
        VStack(spacing: 2) {
            PipArtwork(listening: listening)
                .frame(width: artworkSize.width, height: artworkSize.height)
                .accessibilityHidden(true)
            Text(name).font(.custom(CareTypography.bold, size: 18, relativeTo: .headline)).foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pipIdentity")
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PipArtwork: UIViewRepresentable {
    let listening: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var phase

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 70, height: 56))
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if reduceMotion {
            view.stopAnimating()
            view.animationImages = nil
            view.image = listening ? Self.listeningStill : Self.homeStill
            return
        }
        let image = listening ? Self.listeningImage : Self.homeImage
        guard let image, let first = image.frames.first else {
            view.stopAnimating()
            view.animationImages = nil
            view.image = nil
            return
        }
        if view.image !== first {
            view.stopAnimating()
            view.image = first
            view.animationImages = image.frames
            view.animationDuration = image.duration
        }
        if phase != .active {
            view.stopAnimating()
        } else if !view.isAnimating {
            view.startAnimating()
        }
    }

    // Faint pixels outside the standing silhouette would shift the artwork off center.
    private static let homeImage = load("home-clear", alphaThreshold: 64, padding: 2)
    private static let listeningImage = load("listening-clear")
    private static let homeStill = loadStill("home", alphaThreshold: 64)
    private static let listeningStill = loadStill("listening", alphaThreshold: 5)

    private static func loadStill(_ name: String, alphaThreshold: UInt8) -> UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 420
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let bounds = visibleBounds(of: image, alphaThreshold: alphaThreshold).insetBy(dx: -3, dy: -3)
        return UIImage(cgImage: bounds.isNull ? image : image.cropping(to: bounds) ?? image)
    }

    private struct Animation {
        let frames: [UIImage]
        let duration: TimeInterval
    }

    private static func load(_ name: String, alphaThreshold: UInt8 = 5, padding: CGFloat = 0) -> Animation? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "gif"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var thumbnails: [CGImage] = []
        var bounds = CGRect.null
        var duration = 0.0
        for index in 0..<CGImageSourceGetCount(source) {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                            kCGImageSourceThumbnailMaxPixelSize: 210]
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { continue }
            thumbnails.append(frame)
            bounds = bounds.union(visibleBounds(of: frame, alphaThreshold: alphaThreshold))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            duration += gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
        }
        // Use one crop for the whole loop so Pip stays aligned as the pose changes.
        let crop = bounds.insetBy(dx: -padding, dy: -padding)
        let frames = thumbnails.map { image in
            let cropped = crop.isNull ? image : image.cropping(to: crop) ?? image
            return UIImage(cgImage: cropped)
        }
        return Animation(frames: frames, duration: duration)
    }

    private static func visibleBounds(of frame: CGImage, alphaThreshold: UInt8) -> CGRect {
        let width = frame.width, height = frame.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return .null }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > alphaThreshold {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
        }
        guard right >= left else { return .null }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }
}

struct ChatStamp: View {
    let date: Date
    var body: some View {
        Group {
            if Calendar.current.isDateInToday(date) {
                Text(date, format: .dateTime.hour().minute())
            } else if Calendar.current.isDateInYesterday(date) {
                Text("Yesterday, \(date, format: .dateTime.hour().minute())")
            } else { Text(date, format: .dateTime.month().day().hour().minute()) }
        }.font(CareTypography.caption2).foregroundStyle(.primary.opacity(0.76))
    }
}

struct ChatBackdrop: View {
    let photos: [Data]
    let forest: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var index = 0

    var body: some View {
        ZStack {
            ThemeBackdrop(forest: forest)
            if !photos.isEmpty {
                GeometryReader { bounds in
                    if let image = UIImage(data: photos[index % photos.count]) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: bounds.size.width, height: bounds.size.height).clipped()
                            .overlay(.black.opacity(0.32))
                    }
                }
            }
        }.ignoresSafeArea().accessibilityHidden(true)
        .task(id: reduceMotion || scene != .active || photos.count < 2) {
            index = 0
            guard !reduceMotion, scene == .active, photos.count > 1 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                index = (index + 1) % photos.count
            }
        }
    }
}

struct ChatPersonalization: View {
    let store: CareStore
    let done: () -> Void
    @State private var name: String
    @State private var photos: [Data]
    @State private var selection: [PhotosPickerItem] = []
    @State private var loading = false
    @State private var error: LocalizedStringResource?

    init(store: CareStore, done: @escaping () -> Void) {
        self.store = store
        self.done = done
        _name = State(initialValue: store.profile.name ?? "")
        _photos = State(initialValue: store.photos)
    }

    var body: some View {
        TextField("Baby’s name", text: $name).textFieldStyle(.roundedBorder).frame(minHeight: 48)
        PhotosPicker(selection: $selection, maxSelectionCount: 4, matching: .images) {
            Label("Choose chat photos", systemImage: "photo.on.rectangle").frame(minHeight: 48)
        }
        if !photos.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(photos.indices, id: \.self) { index in
                        if let image = UIImage(data: photos[index]) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64).clipped()
                        }
                    }
                }
            }
            Button("Remove photos") { selection = []; photos = [] }.frame(minHeight: 48)
        }
        if loading { ProgressView("Preparing photos") }
        if let error { Text(error) }
        Button("Save") {
            do { try store.setAppearance(name: name, photos: photos); done() }
            catch { self.error = "Couldn’t save the details. Try again." }
        }.frame(minHeight: 48).disabled(loading)
        .task(id: selection) {
            guard !selection.isEmpty else { loading = false; return }
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            var resized: [Data] = []
            do {
                for item in selection {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                    let jpeg = try await Task.detached {
                        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1200, kCGImageSourceCreateThumbnailWithTransform: true]
                        guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
                              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
                              let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.72) else { throw CocoaError(.fileReadCorruptFile) }
                        return data
                    }.value
                    try Task.checkCancellation()
                    resized.append(jpeg)
                }
                photos = resized
            } catch { if !Task.isCancelled { self.error = "Couldn’t read this photo." } }
        }
    }
}

struct CaptureBatch {
    var entries: [CareEntry] = []

    mutating func observe(_ kind: CareKind) {
        if !entries.contains(where: { $0.kind == kind }) { entries.append(CareEntry(kind: kind)) }
    }

    mutating func hear(_ words: String) {
        let note = words.lowercased()
        var parsed = CareParser.drafts(from: note) ?? []
        if parsed.isEmpty && (note.contains("milk") || note.contains("nursing") || note.contains("breast")) {
            parsed = [CareEntry(kind: .bottle)]
        }
        if parsed.isEmpty, let last = entries.last { parsed = [CareEntry(kind: last.kind)] }
        for detail in parsed {
            observe(detail.kind)
            guard let index = entries.firstIndex(where: { $0.kind == detail.kind }) else { continue }
            if let amount = detail.amount { entries[index].amount = amount; entries[index].unit = detail.unit }
            if detail.diaper != .unspecified { entries[index].diaper = detail.diaper }
            if let milk = detail.milk { entries[index].milk = milk }
            if let side = detail.side { entries[index].side = side }
            if let minutes = detail.nursingMinutes { entries[index].nursingMinutes = minutes }
            if let end = detail.end {
                entries[index].date = detail.date
                entries[index].end = end
            }
            if detail.kind == .bottle || detail.kind == .nursing {
                if note.contains("breast milk") { entries[index].milk = "Breast milk" }
                if let match = note.firstMatch(of: /\b(left|right)\b/) { entries[index].side = String(match.1) }
            }
        }
    }
}

struct MicWave: View {
    let levels: [Double]
    var body: some View {
        Canvas { context, size in
            let step = size.width / 42
            for i in 0..<42 {
                let index = levels.count - 42 + i
                let amplitude = index >= 0 ? levels[index] : 0
                let height = max(2, amplitude * size.height)
                let rect = CGRect(x: CGFloat(i) * step, y: (size.height - height) / 2, width: max(1, step * 0.48), height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(.white))
            }
        }.frame(height: 28).accessibilityHidden(true)
    }
}
