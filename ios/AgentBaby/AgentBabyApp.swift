import SwiftUI
import AVFoundation
import Vision

private let pine = Color(red: 23 / 255, green: 56 / 255, blue: 44 / 255)
private let leaf = Color(red: 216 / 255, green: 233 / 255, blue: 183 / 255)

@main
struct AgentBabyApp: App {
    var body: some Scene {
        WindowGroup { CareHome() }
    }
}

struct CareHome: View {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.scenePhase) private var scene
    @State private var store = CareStore()
    @State private var voice = VoiceCapture()
    @State private var route: Route?
    @State private var tab = Tab.today
    @State private var text = ""
    @State private var drafts: [CareEntry] = []
    @State private var amountInputs: [UUID: String] = [:]
    @State private var correction = ""
    @State private var finishingNap = false
    @State private var feedback: LocalizedStringResource?
    @State private var inputFeedback: LocalizedStringResource?
    @State private var camera = false
    @State private var cameraResult: String?

    private enum Tab: Hashable { case today, history }
    private enum Route: String, Identifiable {
        case type, manual, review, correction
        var id: String { rawValue }
    }

    private var background: Color {
        appearance == .dark
            ? Color(red: 24 / 255, green: 36 / 255, blue: 30 / 255)
            : Color(red: 251 / 255, green: 251 / 255, blue: 245 / 255)
    }

    var body: some View {
        TabView(selection: $tab) {
            page(.today)
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)
            page(.history)
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)
        }
        .tint(appearance == .dark ? leaf : pine)
        .sheet(item: $route) { current in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch current {
                        case .type: typeEntry
                        case .manual: manualEntry
                        case .review: review
                        case .correction: correctBottle
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(background)
                .navigationTitle(title(for: current))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(current == .correction ? "Back" : "Close") {
                            route = current == .correction ? .review : nil
                        }
                            .frame(minWidth: 48, minHeight: 48)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: openCameraResult) {
            CareCamera { result in
                cameraResult = result
                camera = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: scene) { _, phase in
            if phase == .background || (phase == .inactive && voice.recording) { voice.stop() }
        }
        .onChange(of: route) { _, current in
            if current != .type { voice.stop() }
        }
        .onChange(of: voice.transcript) { _, transcript in
            if !transcript.isEmpty { text = transcript }
        }
    }

    private func page(_ page: Tab) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("agentbaby")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(appearance == .dark ? leaf : pine)
                    .accessibilityHidden(true)
                if page == .today {
                    Text("Today").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .foregroundStyle(.secondary)
                    capture
                } else {
                    Text("History").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                }
                if store.unavailable { Text("Care history is unavailable on this device.").foregroundStyle(.secondary) }
                if let feedback { Text(feedback).accessibilityAddTraits(.updatesFrequently) }
                if !store.undoIDs.isEmpty {
                    action("Undo last log", icon: "arrow.uturn.backward") {
                        perform("Last log removed.") { try store.undo() }
                    }
                }
                if page == .today { napCard }
                if page == .today {
                    Text("Recent care").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                let entries = page == .today ? Array(store.entries.prefix(5)) : store.entries
                if entries.isEmpty {
                    Text("Confirmed entries will appear here.").foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    card {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: entry.kind.icon).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.kind.label).font(.headline)
                                entryDetail(entry)
                                Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("careRecord-\(entry.kind.rawValue)")
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(background)
    }

    private var capture: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Log care").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                action("Open camera", icon: "camera", primary: true) { openCamera() }
                action("Tap to talk", icon: "mic") {
                    inputFeedback = nil
                    route = .type
                    voice.start()
                }
                if !drafts.isEmpty {
                    action("Resume review", icon: "pencil") { route = .review }
                }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        action("Type", icon: "keyboard") { openType() }
                        action("Manual entry", icon: "plus") { route = .manual }
                    }
                    VStack {
                        action("Type", icon: "keyboard") { openType() }
                        action("Manual entry", icon: "plus") { route = .manual }
                    }
                }
            }
        }
    }

    @ViewBuilder private var napCard: some View {
        if let start = store.napStart {
            card {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Nap timer running", systemImage: "moon.fill").font(.headline)
                    Text(start, style: .timer).font(.title2.monospacedDigit())
                    action("Finish nap", icon: "stop.fill") {
                        openReview([CareEntry(kind: .nap, date: start, end: .now)], timer: true)
                    }
                }
            }
        } else {
            card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nap timer").font(.headline)
                    Text("Start a timer to log how long a nap lasts.")
                        .foregroundStyle(.secondary)
                    action("Start nap timer", icon: "timer") {
                        perform("Nap timer started.") { try store.startNap() }
                    }
                }
            }
        }
    }

    private var typeEntry: some View {
        Group {
            if voice.recording {
                Label("Listening", systemImage: "waveform").font(.headline)
                action("Stop recording", icon: "stop.fill") { voice.stop() }
            }
            if let message = voice.message ?? inputFeedback {
                Text(message).foregroundStyle(.secondary)
            }
            TextField("Care note", text: Binding(get: { text }, set: { updated in
                voice.stop()
                text = updated
            }), axis: .vertical)
                .accessibilityIdentifier("careNote")
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
            Text("For example, “70 mL bottle and a wet diaper.”")
                .foregroundStyle(.secondary)
            action("Review entries", icon: "arrow.right", primary: true) {
                voice.stop()
                if let entries = CareParser.drafts(from: text) {
                    openReview(entries)
                } else {
                    inputFeedback = "Try a bottle, diaper, or nap note, or enter the details manually."
                }
            }
            action("Manual entry", icon: "plus") { route = .manual }
        }
    }

    private var manualEntry: some View {
        ForEach(CareKind.allCases) { kind in
            action(kind.label, icon: kind.icon) { openReview([CareEntry(kind: kind)]) }
        }
    }

    @State private var selectedDraft = 0

    private var review: some View {
        Group {
            if drafts.count > 1 {
                HStack {
                    action("Previous", icon: "chevron.left") { selectedDraft -= 1 }
                        .disabled(selectedDraft == 0)
                    action("Next", icon: "chevron.right") { selectedDraft += 1 }
                        .disabled(selectedDraft == drafts.count - 1)
                }
                Text("Entry \(selectedDraft + 1) of \(drafts.count)")
            }
            if !text.isEmpty && !finishingNap {
                Text("Check each entry’s time before saving.")
                    .foregroundStyle(.secondary)
            }
            if drafts.indices.contains(selectedDraft) {
                editor(draftBinding(for: drafts[selectedDraft]))
                if !text.isEmpty && drafts[selectedDraft].kind == .bottle {
                    action("Correct bottle amount", icon: "pencil") {
                        correction = ""
                        inputFeedback = nil
                        route = .correction
                    }
                }
            }
            if let inputFeedback { Text(inputFeedback).foregroundStyle(.secondary) }
            action(drafts.count == 1 ? "Confirm entry" : "Confirm all entries", icon: "checkmark", primary: true) {
                guard !drafts.isEmpty else { return }
                guard let entries = validatedDrafts() else { return }
                do {
                    try store.save(entries, finishingNap: finishingNap)
                    feedback = drafts.count == 1 ? "Entry saved." : "\(drafts.count) entries saved."
                    text = ""
                    drafts = []
                    amountInputs = [:]
                    route = nil
                    tab = .today
                } catch {
                    inputFeedback = "Couldn’t save the entries. Your draft is still here."
                }
            }
        }
    }

    private func draftBinding(for entry: CareEntry) -> Binding<CareEntry> {
        Binding {
            drafts.first { $0.id == entry.id } ?? entry
        } set: { updated in
            if let index = drafts.firstIndex(where: { $0.id == entry.id }) {
                drafts[index] = updated
            }
        }
    }

    private var correctBottle: some View {
        Group {
            TextField("Amount correction", text: $correction)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
            Text("For example, “Actually, 80 mL.”").foregroundStyle(.secondary)
            if let inputFeedback { Text(inputFeedback).foregroundStyle(.secondary) }
            action("Apply correction", icon: "checkmark", primary: true) {
                guard let entries = CareParser.drafts(from: correction),
                      entries.count == 1, let entry = entries.first,
                      let amount = entry.amount, amount > 0 else {
                    inputFeedback = "Enter an amount with a unit, such as 80 mL."
                    return
                }
                amountInputs[drafts[selectedDraft].id] = amount.formatted(.number.grouping(.never))
                drafts[selectedDraft].unit = entry.unit
                inputFeedback = nil
                route = .review
            }
        }
    }

    private func editor(_ entry: Binding<CareEntry>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(entry.wrappedValue.kind.label).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            DatePicker("Occurred", selection: entry.date).frame(minHeight: 48)
            switch entry.wrappedValue.kind {
            case .bottle:
                let id = entry.wrappedValue.id
                TextField("Amount", text: Binding(get: { amountInputs[id, default: ""] }, set: { amountInputs[id] = $0 }))
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 48)
                Picker("Unit", selection: entry.unit) {
                    ForEach(BottleUnit.allCases) { unit in Text(unit.rawValue).tag(unit) }
                }
                .frame(minHeight: 48)
            case .diaper:
                Picker("Diaper type", selection: entry.diaper) {
                    ForEach(CareEntry.Diaper.allCases) { kind in Text(kind.label).tag(kind) }
                }
                .frame(minHeight: 48)
            case .nap:
                if let end = entry.end.wrappedValue {
                    DatePicker("Ended", selection: Binding(get: { entry.end.wrappedValue ?? end }, set: { entry.end.wrappedValue = $0 }))
                        .frame(minHeight: 48)
                }
            }
        }
    }

    @ViewBuilder private func entryDetail(_ entry: CareEntry) -> some View {
        if let amount = entry.amount {
            Text("\(amount.formatted()) \(entry.unit.rawValue)")
        } else if entry.kind == .diaper {
            Text(entry.diaper.label)
        } else if let end = entry.end {
            Text(Duration.seconds(end.timeIntervalSince(entry.date)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)))
        }
    }

    private func title(for route: Route) -> LocalizedStringResource {
        switch route {
        case .type: "Describe care"
        case .manual: "Manual entry"
        case .review: "Review care"
        case .correction: "Correct amount"
        }
    }

    private func openType() {
        voice.stop()
        voice.message = nil
        inputFeedback = nil
        route = .type
    }

    private func validatedDrafts() -> [CareEntry]? {
        var entries = drafts
        for index in entries.indices {
            let entry = entries[index]
            if entry.kind == .bottle {
                let input = amountInputs[entry.id, default: ""].trimmingCharacters(in: .whitespaces)
                if input.isEmpty {
                    entries[index].amount = nil
                } else if let amount = try? Decimal(input, format: .number, lenient: false), amount > 0 {
                    entries[index].amount = amount
                } else {
                    selectedDraft = index
                    inputFeedback = "Enter an amount greater than zero."
                    return nil
                }
            }
            if let end = entry.end, end < entry.date {
                selectedDraft = index
                inputFeedback = "Choose an end time after the start."
                return nil
            }
        }
        return entries
    }

    private func openReview(_ entries: [CareEntry], timer: Bool = false) {
        drafts = entries
        amountInputs = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            entry.amount.map { (entry.id, $0.formatted(.number.grouping(.never))) }
        })
        selectedDraft = 0
        finishingNap = timer
        inputFeedback = nil
        route = .review
    }

    private func openCameraResult() {
        guard let result = cameraResult else { return }
        cameraResult = nil
        openType()
        if result.isEmpty {
            inputFeedback = "No care text was found. You can type or enter the details manually."
        } else {
            text = result
        }
    }

    private func openCamera() {
        guard supportsCamera else {
            openType()
            inputFeedback = "Camera is unavailable here. You can type or enter the details manually."
            return
        }
        Task { @MainActor in
            if await AVCaptureDevice.requestAccess(for: .video) {
                camera = true
            } else {
                openType()
                inputFeedback = "Camera access is off. You can type or enter the details manually."
            }
        }
    }

    private var supportsCamera: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["SIMULATE_UNAVAILABLE_CAMERA"] == "1" { return false }
        #endif
        return UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private func perform(_ success: LocalizedStringResource, operation: () throws -> Void) {
        do {
            try operation()
            feedback = success
        } catch {
            feedback = "Couldn’t update your care log. Try again."
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appearance == .dark ? Color.white.opacity(0.07) : .white, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.12)))
    }

    private func action(_ title: LocalizedStringResource, icon: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: icon).accessibilityHidden(true)
            }
            .font(.body.weight(.semibold))
            .frame(minWidth: 48, maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 12)
            .foregroundStyle(primary ? (appearance == .dark ? pine : .white) : .primary)
            .background(primary ? (appearance == .dark ? leaf : pine) : .primary.opacity(0.06), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct CareCamera: UIViewControllerRepresentable {
    let onFinish: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (String?) -> Void

        init(onFinish: @escaping (String?) -> Void) { self.onFinish = onFinish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.85) else {
                onFinish("")
                return
            }
            Task {
                let result = await Task.detached(priority: .userInitiated) {
                    let request = VNRecognizeTextRequest()
                    try? VNImageRequestHandler(data: data).perform([request])
                    return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
                }.value
                onFinish(result)
            }
        }
    }
}
