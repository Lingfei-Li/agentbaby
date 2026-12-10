import SwiftUI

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
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var store = CareStore()
    @State private var voice = VoiceCapture()
    @State private var route: Route?
    @State private var tab = Tab.track
    @State private var text = ""
    @State private var drafts: [CareEntry] = []
    @State private var amountInputs: [UUID: String] = [:]
    @State private var correction = ""
    @State private var finishingNap = false
    @State private var feedback: LocalizedStringResource?
    @State private var inputFeedback: LocalizedStringResource?
    @State private var camera = LiveCamera()
    @AppStorage("cameraPaused") private var cameraPaused = false
    @FocusState private var composing: Bool
    @State private var missingDetailsOnly = false
    @State private var profileBirth: Date?
    @State private var profileWeight = ""
    @State private var profileUnit = BabyProfile.Unit.kg
    @State private var captureTime: Date?
    @State private var menuCandidate: CaptureOffer?

    @State private var offers: [CaptureOffer] = []
    @State private var seenKinds: Set<CareKind> = []
    @State private var reviewing: CaptureOffer?
    @State private var deferredProfile = false
    @State private var dictationPrefix = ""
    @State private var routine = ""
    @State private var showingHistory = false
    @AppStorage("nightAppearance") private var nightAppearance = false
    @AppStorage("showSuggestions") private var showSuggestions = true
    private enum Tab: Hashable { case track, timeline, memory, guide, settings }
    private enum Route {
        case type, manual, review, editDraft, correction, more, profile
    }

    private var background: Color {
        appearance == .dark
            ? Color(red: 24 / 255, green: 36 / 255, blue: 30 / 255)
            : Color(red: 251 / 255, green: 251 / 255, blue: 245 / 255)
    }

    var body: some View {
        TabView(selection: $tab) {
            captureHome
                .tabItem { Label("Track", systemImage: "bubble.left") }
                .tag(Tab.track)
            ledger(timeline: true)
                .tabItem { Label("Timeline", systemImage: "list.bullet") }.tag(Tab.timeline)
            Form {
                Section("Approved routine") {
                    TextField("Routine", text: $routine, axis: .vertical).frame(minHeight: 48)
                    Button("Save routine") { perform("Routine saved.") { try store.setRoutine(routine) } }.frame(minHeight: 48)
                    if store.routine != nil {
                        Button("Forget routine") { perform("Routine removed.") { try store.setRoutine(""); routine = "" } }.frame(minHeight: 48)
                    }
                }
            }.onAppear { routine = store.routine ?? "" }
                .tabItem { Label("Memory", systemImage: "book.closed") }.tag(Tab.memory)
            NavigationStack {
                List {
                    Section("What would help right now?") {
                        Button { showingHistory = true } label: {
                            Label("See what happened last", systemImage: "clock.arrow.circlepath").frame(minHeight: 48)
                        }
                        Link(destination: URL(string: "https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/A-Parents-Guide-to-Safe-Sleep.aspx")!) {
                            Label("Check the sleep space", systemImage: "moon").frame(minHeight: 48)
                        }
                        Link(destination: URL(string: "https://www.healthychildren.org/English/ages-stages/baby/feeding-nutrition/Pages/how-often-and-how-much-should-your-baby-eat.aspx")!) {
                            Label("Notice feeding cues", systemImage: "drop").frame(minHeight: 48)
                        }
                    }
                }
                .navigationTitle("Guide")
                .navigationDestination(isPresented: $showingHistory) { ledger(timeline: false) }
            }
            .tabItem { Label("Guide", systemImage: "lightbulb") }.tag(Tab.guide)
            NavigationStack {
                Form {
                    Toggle("Night appearance", isOn: $nightAppearance).frame(minHeight: 48)
                    Toggle("Proactive suggestions", isOn: $showSuggestions).frame(minHeight: 48)
                    Button("Baby details") { openProfile() }.frame(minHeight: 48)
                }
                .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }.tag(Tab.settings)
        }
        .preferredColorScheme(nightAppearance ? .dark : nil)
        .tint(appearance == .dark ? leaf : pine)
        .sheet(isPresented: Binding(get: { route != nil }, set: { if !$0 { route = nil } })) {
            if let route {
                sheetContent(route)
            }
        }
        .task(id: shouldPreview) {
            await camera.setVisible(shouldPreview)
        }
        .onChange(of: camera.suggestion) { _, kind in
            if shouldPreview, let kind, seenKinds.insert(kind).inserted { offer(kind) }
        }
        .onChange(of: tab) { _, selected in
            voice.stop()
            composing = false
            seenKinds.removeAll()
            if selected != .track {
                reviewing = nil
                offers.removeAll()
            }
            if selected != .guide { showingHistory = false }
        }
        .onChange(of: scene) { _, phase in
            if phase == .background || (phase == .inactive && voice.recording) { voice.stop() }
        }
        .onChange(of: route) { _, current in
            if current != .type && current != .correction { voice.stop() }
            if current == nil { captureTime = nil }
        }
        .onChange(of: voice.transcript) { _, transcript in
            guard !transcript.isEmpty else { return }
            if route == nil && tab == .track { text = dictationPrefix + transcript }
            if route == .type { text = transcript }
            if route == .correction { correction = transcript }
        }
    }

    private func sheetContent(_ current: Route) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch current {
                    case .type: typeEntry
                    case .manual: manualEntry
                    case .review: review
                    case .editDraft: editDraft
                    case .correction: correctBottle
                    case .more: moreActions
                    case .profile: profileEditor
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
                    let returnsToReview = current == .correction || current == .editDraft
                    Button(returnsToReview ? "Back" : "Close") {
                        route = returnsToReview ? .review : nil
                    }
                        .frame(minWidth: 48, minHeight: 48)
                }
            }
        }
    }

    private var shouldPreview: Bool {
        scene == .active && tab == .track && route == nil && !cameraPaused && !composing
    }

    private var captureHome: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.24, green: 0.33, blue: 0.27), Color(red: 0.09, green: 0.16, blue: 0.13)], center: .trailing, startRadius: 12, endRadius: 480)
                .ignoresSafeArea()
            if camera.status == .live && shouldPreview {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.black.opacity(0.68), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            GeometryReader { bounds in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Image(systemName: "waveform").padding(6).foregroundStyle(pine).background(leaf, in: .rect(cornerRadius: 8))
                            Text("agentbaby").foregroundStyle(.white)
                            Spacer()
                        }
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .foregroundStyle(leaf)
                            .accessibilityAddTraits(.isHeader)
                        if let reviewing {
                            Spacer(minLength: 12)
                            CaptureReview(offer: reviewing) { entry in
                                try store.save([entry])
                                self.reviewing = nil
                                feedback = "Entry saved."
                            } discard: { self.reviewing = nil }
                            .id(reviewing.id)
                            .environment(\.colorScheme, appearance)
                        } else {
                            HStack(alignment: .top, spacing: 12) {
                                if !typeSize.isAccessibilitySize { pip }
                                VStack(alignment: .leading, spacing: 6) {
                                    prompt
                                    ForEach(offers) { item in
                                        bubble {
                                            Text(item.message)
                                            bubbleActions {
                                                link(item.action) {
                                                    voice.stop()
                                                    offers.removeAll { $0.id == item.id }
                                                    reviewing = item
                                                }
                                                link("Not now") { offers.removeAll { $0.id == item.id } }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if let feedback { Text(feedback).foregroundStyle(.white) }
                        if !store.undoIDs.isEmpty {
                            action("Undo last log", icon: "arrow.uturn.backward") {
                                perform("Last log removed.") { try store.undo() }
                            }
                        }
                        if !drafts.isEmpty {
                            action("Resume review", icon: "pencil") { route = .review }
                        }

                    }
                    .padding(16)
                    .frame(maxWidth: 560, minHeight: bounds.size.height, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if voice.recording {
                    Label("Listening", systemImage: "mic.fill")
                    ProgressView(value: voice.level).accessibilityLabel("Microphone level")
                } else if let message = voice.message { Text(message) }
                if reviewing == nil {
                    Text(cameraLabel).font(.caption).padding(7).background(.black.opacity(0.65), in: .capsule)
                    composer
                }
            }.padding(.horizontal, 8).foregroundStyle(.white)
        }
    }

    private var pip: some View {
        ZStack(alignment: .top) {
            Capsule().fill(leaf).frame(width: 21, height: 10)
                .rotationEffect(.degrees(-34)).offset(x: 7)
            RoundedRectangle(cornerRadius: 17)
                .fill(Color(red: 0.98, green: 0.90, blue: 0.72))
                .frame(width: 43, height: 35)
                .overlay {
                    HStack(spacing: 9) {
                        Circle().fill(pine).frame(width: 4, height: 5)
                        Circle().fill(pine).frame(width: 4, height: 5)
                    }
                }
                .offset(y: 12)
        }
        .frame(width: 48, height: 50)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var prompt: some View {
        if let start = store.napStart {
            let key = "nap-\(start.timeIntervalSinceReferenceDate)"
            if showSuggestions && store.hiddenSuggestion != key {
                card(onPreview: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Next up").font(.caption.weight(.semibold))
                        Text("Nap timer running").font(.headline)
                        Text("Started at \(start, format: .dateTime.hour().minute()).")
                        Text(start, style: .timer).monospacedDigit()
                        action("Finish nap", icon: "stop.fill") { finishNap(start) }
                        action("Dismiss", icon: "xmark") { dismissSuggestion(key) }
                    }
                }
            }
        } else if let latest = store.entries.first, Date.now.timeIntervalSince(latest.date) >= 0,
                  Date.now.timeIntervalSince(latest.date) < 86_400 {
            let key = latest.id.uuidString
            if showSuggestions && store.hiddenSuggestion != key {
                card(onPreview: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Next up").font(.caption.weight(.semibold))
                        Text("Catch up on care").font(.headline)
                        Text("Your last entry was at \(latest.date, format: .dateTime.hour().minute()).")
                        action("View history", icon: "clock") { tab = .guide; showingHistory = true }
                        action("Dismiss", icon: "xmark") { dismissSuggestion(key) }
                    }
                }
            }
        }
        if !deferredProfile && store.showProfilePrompt && !store.unavailable {
            bubble {
                VStack(alignment: .leading, spacing: 8) {
                    if store.profile.birthDate == nil && store.profile.weight == nil {
                        Text("When you have a moment, add your baby’s birth date and current weight.")
                    } else if store.profile.birthDate == nil {
                        Text("When you have a moment, add your baby’s birth date.")
                    } else {
                        Text("When you have a moment, add your baby’s current weight.")
                    }
                    bubbleActions {
                        link("Add details") { openProfile(missingOnly: true) }
                        link("Later") { deferredProfile = true }
                    }
                }
            }
        }
    }

    private func bubble<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2, content: content)
            .font(.subheadline).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(pine)
            .background(Color(red: 0.984, green: 0.984, blue: 0.961), in: .rect(cornerRadius: 16))
    }

    private func bubbleActions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        return layout { content() }
    }

    private func link(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).bold().underline().frame(minWidth: 48, minHeight: 48) }
            .buttonStyle(.plain)
    }

    private func offer(_ kind: CareKind) {
        guard !offers.contains(where: { $0.kind == kind }) else { return }
        offers.append(CaptureOffer(kind: kind))
    }

    private var cameraLabel: LocalizedStringResource {
        if cameraPaused { return "Camera paused" }
        if composing { return "Type a care note" }
        switch camera.status {
        case .live:
            switch camera.suggestion {
            case .bottle: return "Possible bottle"
            case .diaper: return "Possible diaper"
            default: return "Live camera"
            }
        case .starting: return "Starting camera…"
        case .denied: return "Camera access is off"
        case .unavailable: return "Camera unavailable"
        case .idle: return "Camera preview"
        }
    }

    private var composer: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    composerField
                    HStack {
                        composerButton("More actions", icon: "plus", action: openMore)
                        Spacer(minLength: 0)
                        composerActions
                    }
                }
            } else {
                HStack(spacing: 4) {
                    composerButton("More actions", icon: "plus", action: openMore)
                    composerField
                    composerActions
                }
            }
        }
        .padding(8)
        .frame(maxWidth: 550)
        .background(pine, in: .rect(cornerRadius: 30)).environment(\.colorScheme, .dark)
        .overlay(RoundedRectangle(cornerRadius: 30).strokeBorder(.primary.opacity(0.2)))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var composerActions: some View {
        Group {
            composerButton(voice.recording ? "Stop recording" : "Tap to talk", icon: voice.recording ? "stop.fill" : "mic") {
                if voice.recording { voice.stop() } else { startVoice() }
            }
            composerButton("Send note", icon: "arrow.up", primary: true, action: submitNote)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var composerField: some View {
        TextField("Ask or log…", text: Binding(get: { text }, set: { voice.stop(); text = $0 }), prompt: Text("Ask or log…")
            .foregroundStyle(Color(red: 0.78, green: 0.82, blue: 0.79)))
            .accessibilityLabel("Type a care note")
            .accessibilityIdentifier("homeNote")
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 6)
            .focused($composing)
            .submitLabel(.send)
            .onSubmit(submitNote)
    }

    private func composerButton(_ title: LocalizedStringResource, icon: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 48, height: 48)
                .foregroundStyle(primary ? pine : Color.primary)
                .background(primary ? leaf : .primary.opacity(0.08), in: .circle)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    private func openMore() {
        composing = false
        menuCandidate = camera.status == .live ? camera.suggestion.map { CaptureOffer(kind: $0) } : nil
        route = .more
    }

    private func startVoice() {
        composing = false
        inputFeedback = nil
        dictationPrefix = text.isEmpty ? "" : text + " "
        voice.start()
    }

    private func submitNote() {
        composing = false
        voice.stop()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if note.contains("?") || note.contains(/^(what|when|how|can|should|did|is)\b/) {
            answerCareQuestion(note)
        } else if let entries = CareParser.drafts(from: text, now: captureTime ?? .now) {
            captureTime = nil
            openReview(entries)
        } else {
            route = .type
            inputFeedback = "Try a bottle, diaper, or nap note, or enter the details manually."
        }
    }

    private func answerCareQuestion(_ note: String) {
        route = .type
        if note.contains("last") || note.contains("latest") {
            let kind = CareKind.allCases.first { note.contains($0.rawValue) }
            if let entry = store.entries.first(where: { kind == nil || $0.kind == kind }) {
                inputFeedback = "Last matching entry: \(entry.kind.label), \(entry.date, format: .dateTime.month().day().hour().minute())."
            } else {
                inputFeedback = "There’s no matching entry in History yet."
            }
        } else {
            inputFeedback = "You can ask about your last bottle, diaper, or nap, or describe what happened to prepare a log."
        }
    }

    private func captureItem() {
        composing = false
        let now = Date.now
        captureTime = nil
        if let menuCandidate {
            reviewing = menuCandidate
            route = nil
        } else {
            captureTime = now
            openType()
            switch (cameraPaused, camera.status) {
            case (true, _): inputFeedback = "Camera is paused. You can type or enter the details manually."
            case (_, .denied): inputFeedback = "Camera access is off. You can type or enter the details manually."
            case (_, .unavailable): inputFeedback = "Camera is unavailable here. You can type or enter the details manually."
            default: inputFeedback = "What would you like to log?"
            }
        }
    }

    private var moreActions: some View {
        Group {
            CaptureAttachment { note in
                text = text.isEmpty ? note : text + "\n" + note
                inputFeedback = nil
                route = .type
            }
            action("Capture item", icon: "camera", action: captureItem)
            #if DEBUG
            action("Sample bottle", icon: "drop") { route = nil; offer(.bottle) }
            action("Sample diaper", icon: "square.stack") { route = nil; offer(.diaper) }
            #endif
            action("Manual entry", icon: "plus") { route = .manual }
            action("Baby details", icon: "pencil") { openProfile() }
            if let start = store.napStart {
                action("Finish nap", icon: "stop.fill") { finishNap(start) }
            } else {
                action("Start nap timer", icon: "timer") {
                    perform("Nap timer started.") { try store.startNap() }
                    if store.napStart != nil { route = nil }
                }
            }
            action(cameraPaused ? "Resume camera" : "Pause camera", icon: cameraPaused ? "play" : "pause") {
                cameraPaused.toggle()
                route = nil
            }
        }
    }

    private func dismissSuggestion(_ key: String) {
        do { try store.dismissSuggestion(key) }
        catch { feedback = "Couldn’t dismiss the prompt. Try again." }
    }

    private func finishNap(_ start: Date) {
        openReview([CareEntry(kind: .nap, date: start, end: .now)], timer: true)
    }

    private func openProfile(missingOnly: Bool = false) {
        missingDetailsOnly = missingOnly
        let profile = store.profile
        profileBirth = profile.birthDate.flatMap { Calendar(identifier: .gregorian).date(from: $0) }
        profileWeight = profile.weight?.formatted(.number.grouping(.never)) ?? ""
        profileUnit = profile.unit
        inputFeedback = nil
        route = .profile
    }

    @ViewBuilder private var profileEditor: some View {
        Text("Add the details you know. You can update them later.").foregroundStyle(.secondary)
        if !missingDetailsOnly || store.profile.birthDate == nil {
            if let birth = profileBirth {
                DatePicker("Birth date", selection: Binding(get: { profileBirth ?? birth }, set: { profileBirth = $0 }),
                           in: ...Date.now, displayedComponents: .date)
                    .frame(minHeight: 48)
                action("Clear birth date", icon: "xmark") { profileBirth = nil }
            } else {
                action("Add birth date", icon: "calendar") { profileBirth = .now }
            }
        }
        if !missingDetailsOnly || store.profile.weight == nil {
            TextField("Current weight", text: $profileWeight)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
            Picker("Weight unit", selection: $profileUnit) {
                ForEach(BabyProfile.Unit.allCases) { unit in Text(unit.rawValue).tag(unit) }
            }
            .frame(minHeight: 48)
        }
        if let inputFeedback { Text(inputFeedback).foregroundStyle(.secondary) }
        action("Save details", icon: "checkmark", primary: true) {
            let input = profileWeight.trimmingCharacters(in: .whitespaces)
            let weight = try? Decimal(input, format: .number, lenient: false)
            guard input.isEmpty || (weight ?? 0) > 0 else {
                inputFeedback = "Enter a weight greater than zero."
                return
            }
            let birth = profileBirth.map { Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: $0) }
            do {
                try store.saveProfile(BabyProfile(birthDate: birth, weight: weight, unit: profileUnit))
                deferredProfile = true
                route = nil
            } catch {
                inputFeedback = "Couldn’t save the details. Try again."
            }
        }
    }

    private func ledger(timeline: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(timeline ? "Timeline" : "History").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                if timeline { Text("Upcoming").font(.headline); Text("No check-ins scheduled"); Text("Confirmed").font(.headline) }
                if store.unavailable { Text("Care history is unavailable on this device.").foregroundStyle(.secondary) }
                if let feedback { Text(feedback).accessibilityAddTraits(.updatesFrequently) }
                if !store.undoIDs.isEmpty {
                    action("Undo last log", icon: "arrow.uturn.backward") {
                        perform("Last log removed.") { try store.undo() }
                    }
                }
                if store.entries.isEmpty {
                    Text("Confirmed entries will appear here.").foregroundStyle(.secondary)
                }
                ForEach(store.entries) { entry in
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
                submitNote()
            }
            if !voice.recording {
                action("Tap to talk", icon: "mic") { voice.start() }
            }
            action("Manual entry", icon: "plus") { route = .manual }
        }
    }

    private var manualEntry: some View {
        ForEach(CareKind.allCases) { kind in
            action(kind.label, icon: kind.icon) {
                openReview([CareEntry(kind: kind, date: captureTime ?? .now)])
                captureTime = nil
            }
        }
    }

    @State private var selectedDraft = 0

    private var review: some View {
        Group {
            if !text.isEmpty && !finishingNap {
                Text(text).foregroundStyle(.secondary)
                Text("Check each entry’s time before saving.")
                    .foregroundStyle(.secondary)
            }
            if drafts.count > 1 {
                ForEach(Array(drafts.enumerated()), id: \.element.id) { index, entry in
                    draftRow(entry, index: index)
                }
            } else if let entry = drafts.first {
                editor(draftBinding(for: entry))
            }
            if !text.isEmpty, let bottle = correctionTarget {
                action("Type a correction", icon: "keyboard") { openCorrection(for: bottle) }
                action("Speak a correction", icon: "mic") {
                    openCorrection(for: bottle)
                    voice.start()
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
                    tab = .track
                } catch {
                    inputFeedback = "Couldn’t save the entries. Your draft is still here."
                }
            }
        }
    }

    private var correctionTarget: Int? {
        let bottles = drafts.indices.filter { drafts[$0].kind == .bottle }
        return bottles.count == 1 ? bottles.first : nil
    }

    private func draftRow(_ entry: CareEntry, index: Int) -> some View {
        Button {
            selectedDraft = index
            route = .editDraft
        } label: {
            card {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.kind.label).font(.headline)
                        if entry.kind == .bottle, let amount = amountInputs[entry.id], !amount.isEmpty {
                            Text("\(amount) \(entry.unit.rawValue)")
                        } else {
                            entryDetail(entry)
                        }
                        Text(entry.date, format: .dateTime.month().day().hour().minute())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward").accessibilityHidden(true)
                }
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("draft-\(index)")
    }

    @ViewBuilder private var editDraft: some View {
        if drafts.indices.contains(selectedDraft) {
            editor(draftBinding(for: drafts[selectedDraft]))
            action("Done", icon: "checkmark", primary: true) { route = .review }
        }
    }

    private func openCorrection(for index: Int) {
        selectedDraft = index
        correction = ""
        inputFeedback = nil
        voice.message = nil
        route = .correction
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
            if voice.recording {
                Label("Listening", systemImage: "waveform")
                action("Stop recording", icon: "stop.fill") { voice.stop() }
            }
            TextField("Amount correction", text: Binding(get: { correction }, set: { updated in
                voice.stop()
                correction = updated
            }))
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
            Text("For example, “Actually, 80 mL.”").foregroundStyle(.secondary)
            if let message = voice.message ?? inputFeedback { Text(message).foregroundStyle(.secondary) }
            action("Apply correction", icon: "checkmark", primary: true) {
                voice.stop()
                voice.message = nil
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
        case .editDraft: "Edit entry"
        case .correction: "Correct amount"
        case .more: "More actions"
        case .profile: "About your baby"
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

    private func perform(_ success: LocalizedStringResource, operation: () throws -> Void) {
        do {
            try operation()
            feedback = success
        } catch {
            feedback = "Couldn’t update your care log. Try again."
        }
    }

    private func card<Content: View>(onPreview: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        let surface = onPreview ? Color(red: 0.15, green: 0.23, blue: 0.20)
            : (appearance == .dark ? Color.white.opacity(0.07) : .white)
        return content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(surface, in: .rect(cornerRadius: 20))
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
