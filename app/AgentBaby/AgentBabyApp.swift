import SwiftUI

private let pine = Color(red: 23 / 255, green: 56 / 255, blue: 44 / 255)
private let leaf = Color(red: 216 / 255, green: 233 / 255, blue: 183 / 255)

@main
struct AgentBabyApp: App {
    init() { CareTypography.install() }

    var body: some Scene {
        WindowGroup { CareHomeRoot() }
    }
}

private struct CareHomeRoot: View {
    @State private var session = UUID()
    var body: some View { CareHome(didReset: { session = UUID() }).id(session) }
}

struct CareHome: View {
    let didReset: () -> Void
    @State private var confirmingReset = false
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
    @State private var sampleWords = "Breast milk, 30 mL, left"

    @State private var seenKinds: Set<CareKind> = []
    @State private var reviewing: CaptureOffer?
    @State private var deferredProfile = false
    @State private var capturing = false
    @State private var captureBatch = CaptureBatch()
    @State private var levels: [Double] = []
    @State private var responseTask: Task<Void, Never>?
    @State private var respondingTo: UUID?
    @State private var reviewMessageID: UUID?
    @State private var collapsedReview = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var routine = ""
    @State private var showingHistory = false
    @AppStorage("nightAppearance") private var nightAppearance = false
    @AppStorage("showSuggestions") private var showSuggestions = true
    private let starterMemories: [LocalizedStringResource] = [
        "Sam takes over the evening handoff.",
        "We keep spare diapers in the hallway basket.",
        "We sing the same lullaby before naps."
    ]
    private enum Tab: Hashable { case track, timeline, memory, guide, settings }
    private enum Route {
        case checkIn, type, manual, editDraft, correction, more, profile, personalization, sampleVoice
    }

    private var background: Color {
        appearance == .dark
            ? Color(red: 24 / 255, green: 36 / 255, blue: 30 / 255)
            : Color(red: 251 / 255, green: 251 / 255, blue: 245 / 255)
    }

    var body: some View {
        TabView(selection: Binding(get: { tab }, set: { destination in
            if capturing { endCapture() }
            tab = destination
        })) {
            captureHome
                .tabItem { Label("Track", systemImage: "bubble.left") }
                .tag(Tab.track)
            tabPanel("Timeline") { ledger(timeline: true) }
                .tabItem { Label("Timeline", systemImage: "list.bullet") }.tag(Tab.timeline)
            tabPanel("Memory") {
                Form {
                    Section("Approved routine") {
                        TextField("Routine", text: $routine, axis: .vertical).frame(minHeight: 48)
                        Button("Save routine") { perform("Routine saved.") { try store.setRoutine(routine) } }.frame(minHeight: 48)
                        if store.routine != nil {
                            Button("Forget routine") { perform("Routine removed.") { try store.setRoutine(""); routine = "" } }.frame(minHeight: 48)
                        }
                    }
                    if store.routine == nil {
                        Section("Try a starter memory") {
                            ForEach(starterMemories.indices, id: \.self) { index in
                                Button { routine = String(localized: starterMemories[index]) } label: {
                                    Text(starterMemories[index]).frame(minHeight: 48)
                                }
                            }
                        }
                    }
                }.onAppear { routine = store.routine ?? "" }
            }
                .tabItem { Label("Memory", systemImage: "book.closed") }.tag(Tab.memory)
            tabPanel("Guide") {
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
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(isPresented: $showingHistory) { ledger(timeline: false) }
                }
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
        .onDisappear { stopReply() }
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
            if shouldPreview, let kind, seenKinds.insert(kind).inserted { captureBatch.observe(kind) }
        }
        .onChange(of: tab) { _, selected in
            endCapture()
            composing = false
            seenKinds.removeAll()
            if selected != .track {
                reviewing = nil
            }
            if selected != .guide { showingHistory = false }
        }
        .onChange(of: scene) { _, phase in
            if phase == .background { endCapture(); stopReply() }
            else if phase == .inactive && voice.recording { voice.stop() }
        }
        .onChange(of: route) { _, current in
            if current != .manual { activityQuery = "" }
            if !capturing && current != .type && current != .correction { voice.stop() }
        }
        .onChange(of: voice.transcript) { _, transcript in
            guard !transcript.isEmpty else { return }
            if route == .type { text = transcript }
            if route == .correction { correction = transcript }
        }
        .onChange(of: voice.completedTurn) { _, _ in
            guard capturing, scene == .active, !voice.transcript.isEmpty else { return }
            captureBatch.hear(voice.transcript)
            voice.start()
        }
        .onChange(of: voice.level) { _, level in
            if capturing && voice.recording { levels = Array((levels + [level]).suffix(42)) }
        }
    }

    @ViewBuilder private func tabPanel<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: @escaping () -> Content) -> some View {
        if capturing {
            captureHome
        } else {
            GeometryReader { geometry in
                ZStack {
                    ChatBackdrop(photos: store.photos)
                    VStack(spacing: 4) {
                        identity
                        Spacer(minLength: 0)
                        VStack(spacing: 0) {
                            HStack {
                                Text(title).font(.headline)
                                Spacer()
                                Button("Minimize") { tab = .track }.frame(minHeight: 48)
                            }.padding(.horizontal)
                            Divider()
                            content()
                                .scrollContentBackground(.hidden)
                        }
                        .frame(maxWidth: 560, maxHeight: geometry.size.height * (typeSize.isAccessibilitySize ? 0.84 : 0.65))
                        .background(background, in: .rect(cornerRadius: 22))
                        .clipShape(.rect(cornerRadius: 22))
                        .padding(.horizontal, 12)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        }
    }

    private func sheetContent(_ current: Route) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch current {
                    case .checkIn:
                        TextField("Check-in name", text: $checkIn.title).frame(minHeight: 48)
                        DatePicker("Check-in time", selection: $checkIn.due, in: Date.now...).frame(minHeight: 48)
                        Text("This check-in appears on Timeline.").font(.footnote)
                        action("Confirm check-in", icon: "checkmark", primary: true) {
                            checkIn.title = checkIn.title.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !checkIn.title.isEmpty, checkIn.due > Date.now else {
                                inputFeedback = "Choose a name and a future time."
                                return
                            }
                            do {
                                try store.schedule(checkIn)
                                route = nil
                                tab = .timeline
                            } catch { inputFeedback = "Couldn’t update your care log. Try again." }
                        }.disabled(checkIn.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || checkIn.due <= .now)
                        if let inputFeedback { Text(inputFeedback) }
                    case .type: typeEntry
                    case .manual: manualEntry
                    case .editDraft: editDraft
                    case .correction: correctBottle
                    case .more: moreActions
                    case .profile: profileEditor
                    case .sampleVoice:
                        TextField("Voice sample", text: $sampleWords).frame(minHeight: 48)
                        action("Test voice capture", icon: "waveform") {
                            route = nil
                            beginCapture()
                            captureBatch.hear(sampleWords)
                        }
                    case .personalization: ChatPersonalization(store: store) { route = .profile }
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
                        route = current == .personalization ? .profile : nil
                    }
                        .frame(minWidth: 48, minHeight: 48)
                }
            }
        }
    }

    private var shouldPreview: Bool {
        capturing && scene == .active && route == nil && !cameraPaused && !composing
    }

    private var captureHome: some View {
        ZStack {
            ChatBackdrop(photos: capturing ? [] : store.photos)
            if camera.status == .live && shouldPreview {
                Group {
                    #if DEBUG && targetEnvironment(simulator)
                    if let frame = camera.simulatorFrame {
                        GeometryReader { bounds in
                            Image(uiImage: frame).resizable().scaledToFill()
                                .frame(width: bounds.size.width, height: bounds.size.height).clipped()
                        }
                    } else { CameraPreview(session: camera.session) }
                    #else
                    CameraPreview(session: camera.session)
                    #endif
                }
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.black.opacity(0.68), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            if capturing {
                captureSession
            } else {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                prompt
                                Spacer(minLength: store.chat.isEmpty ? 0 : 12)
                                ForEach(store.chat) { line in
                                    VStack(alignment: line.caregiver ? .trailing : .leading, spacing: 4) {
                                        ChatStamp(date: line.date)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(CareTypography.message(respondingTo == line.id ? String(localized: "Pip is replying…") : line.text))
                                            if let pending = line.pendingEntries, line.id != reviewMessageID {
                                                chatAction("Review draft") { openReview(pending, messageID: line.id) }
                                            }
                                            if line.addEntry == true { chatAction("Add an entry") { route = .manual } }
                                            if let kind = line.offer, line.resolved != true {
                                                let item = CaptureOffer(kind: kind, time: line.date)
                                                bubbleActions {
                                                    chatAction(item.action) { resolve(line, item: item, accept: true) }.accessibilityIdentifier("observation-" + kind.rawValue)
                                                    link("Not now") { resolve(line, item: item, accept: false) }
                                                }
                                            }
                                        }
                                        .padding(12).foregroundStyle(pine)
                                        .background((line.caregiver ? leaf : Color.white).opacity(reduceTransparency ? 1 : 0.80), in: .rect(cornerRadius: 14))
                                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
                                    }
                                    .padding(line.caregiver ? .leading : .trailing, typeSize.isAccessibilitySize ? 0 : 30)
                                    .frame(maxWidth: .infinity, alignment: line.caregiver ? .trailing : .leading)
                                }
                                if let reviewing {
                                    CaptureReview(offer: reviewing) { entry in
                                        try store.save([entry])
                                        self.reviewing = nil
                                        feedback = "Entry saved."
                                    } discard: { self.reviewing = nil }
                                    .id(reviewing.id).environment(\.colorScheme, appearance)
                                }
                                if !drafts.isEmpty {
                                    if collapsedReview {
                                        action("Resume review", icon: "pencil") { collapsedReview = false }
                                    } else {
                                        bubble {
                                            review
                                            link("Close") { collapsedReview = true }
                                        }
                                    }
                                }
                                if let feedback, store.chat.last?.text != String(localized: feedback) { Text(feedback) }
                                if !store.undoIDs.isEmpty { undoAction }
                                if reviewing == nil && (drafts.isEmpty || collapsedReview) {
                                    suggestions
                                }
                                Color.clear.frame(height: 1).id("bottom")
                            }
                            .padding(.horizontal, 16).padding(.top, 76).padding(.bottom, 12)
                            .frame(maxWidth: 560, minHeight: geometry.size.height, alignment: .topLeading).frame(maxWidth: .infinity)
                        }
                        .onChange(of: store.chat.count + drafts.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                        .onChange(of: reviewing?.id) { _, id in if id != nil { proxy.scrollTo("bottom", anchor: .bottom) } }
                        .scrollDismissesKeyboard(.interactively)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09), .init(color: .black, location: 0.98), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    }
                }
                .overlay(alignment: .top) { identity.background(LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)).allowsHitTesting(false) }
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if capturing { captureControls }
            else if reviewing == nil && (drafts.isEmpty || collapsedReview) { composer }
        }
    }

    private var identity: some View {
        PipIdentity(name: store.profile.name.flatMap { $0.isEmpty ? nil : $0 } ?? "agentbaby", listening: capturing)
            .frame(maxWidth: .infinity).padding(.vertical, 4)
    }

    private var pendingCapture: CaptureBatch {
        var batch = captureBatch
        if !voice.transcript.isEmpty { batch.hear(voice.transcript) }
        return batch
    }

    private var captureSession: some View {
        VStack(spacing: 8) {
            identity
            bubble { Text("Speak or show me a care item. I’ll pick out the details for you to confirm.").bold() }
            Text(cameraLabel).font(.caption)
            Spacer()
            ScrollView {
                if !pendingCapture.entries.isEmpty {
                    bubble {
                        Text("Ready to log?").font(.caption)
                        ForEach(pendingCapture.entries) { entry in
                            HStack {
                                Text(entry.milk ?? String(localized: entry.kind.label)).bold()
                                entryDetail(entry)
                            }
                        }
                        action("Confirm", icon: "checkmark", primary: true, action: saveCapture)
                    }
                }
                if let feedback { Text(feedback) }
                if !store.undoIDs.isEmpty { undoAction }
            }.defaultScrollAnchor(.bottom).frame(maxHeight: 210)
        }.padding(.horizontal, 16)
    }

    private var undoAction: some View {
        action("Undo last log", icon: "arrow.uturn.backward") {
            perform("Last log removed.") { try store.undo() }
        }
    }

    private var captureControls: some View {
        HStack {
            composerButton("Exit multimodal mode", icon: "arrow.backward", primary: true, action: endCapture)
            if voice.recording {
                Text("Listening").font(.caption)
                MicWave(levels: levels)
            } else {
                Text(voice.starting ? "Starting microphone…" : "Mic unavailable").font(.caption)
                Spacer()
            }
        }
        .padding(.trailing, 14).foregroundStyle(.white)
        .background(pine, in: .capsule).padding(.horizontal, 12).padding(.vertical, 6)
    }

    private func beginCapture() {
        stopReply()
        composing = false
        capturing = true
        feedback = nil
        seenKinds.removeAll()
        voice.start()
    }

    private func endCapture() {
        voice.stop()
        capturing = false
        captureBatch = CaptureBatch()
        levels.removeAll()
    }

    private func saveCapture() {
        let pending = pendingCapture.entries
        guard !pending.isEmpty else { return }
        do {
            try store.save(pending)
            voice.stop()
            captureBatch = CaptureBatch()
            voice.start()
            feedback = "Entry saved."
        } catch { feedback = "Couldn’t save. Your draft is still here." }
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
                        Text("When you have a moment, add my birth date and current weight.")
                    } else if store.profile.birthDate == nil {
                        Text("When you have a moment, add my birth date.")
                    } else {
                        Text("When you have a moment, add my current weight.")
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
            .font(CareTypography.chat).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(pine)
            .background(Color(red: 0.984, green: 0.984, blue: 0.961).opacity(reduceTransparency ? 1 : 0.80), in: .rect(cornerRadius: 16))
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
            .environment(\.colorScheme, .light)
    }

    private func bubbleActions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        return layout { content() }
    }

    private func chatAction(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.bold()).frame(minWidth: 48, maxWidth: .infinity, minHeight: 48)
                .background(Color.white.opacity(0.66), in: .rect(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func link(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).bold().underline().frame(minWidth: 48, minHeight: 48) }
            .buttonStyle(.plain)
    }

    private func offer(_ kind: CareKind) {
        guard !store.chat.contains(where: { $0.offer == kind && $0.resolved != true }) else { return }
        let item = CaptureOffer(kind: kind)
        do { try store.appendChat([ChatLine(caregiver: false, text: String(localized: item.message), offer: kind)]) }
        catch { feedback = "Couldn’t update your care log. Try again." }
    }

    private func resolve(_ line: ChatLine, item: CaptureOffer, accept: Bool) {
        do {
            try store.resolveOffer(line.id, reply: accept ? String(localized: item.action) : String(localized: "Not now"))
            if accept { reviewing = item }
        } catch { feedback = "Couldn’t update your care log. Try again." }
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
        .padding(4)
        .frame(maxWidth: 550)
        .background {
            if reduceTransparency {
                Capsule().fill(pine)
            } else {
                Capsule().fill(.ultraThinMaterial)
                    .overlay {
                        Capsule().fill(LinearGradient(colors: [leaf.opacity(0.18), pine.opacity(0.78), pine.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
        }
        .overlay(Capsule().strokeBorder(.white.opacity(0.55)))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var composerActions: some View {
        composerButton("Start multimodal mode", icon: "sparkle", primary: true, action: beginCapture)
    }

    private var composerField: some View {
        TextField("Ask or log…", text: Binding(get: { text }, set: { voice.stop(); stopReply(); text = $0 }), prompt: Text("Ask or log…")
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
        route = .more
    }

    private var suggestions: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)) {
            suggestion("Log a feed", kind: .bottle)
            suggestion("Log a diaper", kind: .diaper)
            suggestion("What should I do now?")
            suggestion("What’s in the next 30 minutes?")
        }
    }

    private func suggestion(_ label: LocalizedStringResource, kind: CareKind? = nil) -> some View {
        chatAction(label) {
            let message = String(localized: label)
            if let kind {
                stopReply()
                do {
                    try store.appendChat([ChatLine(caregiver: true, text: message)])
                    openReview([CareEntry(kind: kind)])
                } catch { feedback = "Couldn’t send your message. Try again." }
            } else { sendMessage(message) }
        }.foregroundStyle(pine).accessibilityIdentifier("suggest-" + String(localized: label))
    }

    private func submitNote() {
        sendMessage(text, clearComposer: true)
    }

    private func sendMessage(_ message: String, clearComposer: Bool = false) {
        composing = false
        voice.stop()
        let submitted = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitted.isEmpty else { return }
        let note = submitted.lowercased()
        var replacing: UUID?
        let reply: ChatLine
        var useModel = false
        if note.contains("?") || note.contains(/^(what|when|how|can|should|did|is)\b/) {
            let answer = answerCareQuestion(note)
            useModel = answer == nil
            reply = ChatLine(caregiver: false, text: String(localized: answer ?? "You can ask about my latest care or tell me what happened."), addEntry: store.entries.isEmpty && (note.contains("last") || note.contains("latest")))
        } else if note.contains(/^(actually|correction|change (?:it|the amount))\b/),
                  let previous = store.chat.last(where: { $0.pendingEntries != nil }),
                  var entries = previous.pendingEntries,
                  let correction = CareParser.drafts(from: note)?.first, let amount = correction.amount,
                  entries.filter({ $0.kind == .bottle }).count == 1,
                  let index = entries.firstIndex(where: { $0.kind == .bottle }) {
            entries[index].amount = amount
            entries[index].unit = correction.unit
            replacing = previous.id
            reply = ChatLine(caregiver: false, text: String(localized: "I updated the draft to \(amount.formatted()) \(correction.unit.rawValue)."), pendingEntries: entries)
        } else if let entries = CareParser.drafts(from: submitted) {
            let response: LocalizedStringResource = entries.count == 1
                ? "I’ve drafted a \(entries[0].kind.label) entry. Review it when you’re ready to save."
                : "I’ve drafted \(entries.count) care entries. You can review and save them together."
            reply = ChatLine(caregiver: false, text: String(localized: response), pendingEntries: entries)
        } else {
            let greeting = ["hi", "hello", "hey"].contains(note)
            useModel = !greeting
            let response: LocalizedStringResource = greeting
                ? "Hi! What would you like to ask or log?"
                : "What would you like help with? You can ask about the last feed or tell me what happened."
            reply = ChatLine(caregiver: false, text: String(localized: response))
        }
        do {
            try store.appendChat([ChatLine(caregiver: true, text: submitted), reply], replacingDraft: replacing)
            stopReply()
            if useModel && PipConversation.canGenerate {
                respondingTo = reply.id
                let thread = Array(store.chat.suffix(9).dropLast())
                responseTask = Task {
                    defer { if respondingTo == reply.id { respondingTo = nil } }
                    guard let response = try? await PipConversation.respond(to: thread), !response.isEmpty,
                          !Task.isCancelled, respondingTo == reply.id else { return }
                    do { try store.updateReply(reply.id, text: response) }
                    catch { feedback = "Couldn’t update your care log. Try again." }
                }
            }
            if clearComposer { text = "" }
            feedback = nil
            inputFeedback = nil
            tab = .track
            route = nil
            if let replacing, reviewMessageID == replacing { drafts = []; reviewMessageID = nil }
        } catch { feedback = "Couldn’t send your message. Try again." }
    }

    private func stopReply() {
        responseTask?.cancel()
        responseTask = nil
        respondingTo = nil
    }

    private func answerCareQuestion(_ note: String) -> LocalizedStringResource? {
        if note.contains("next 30 minutes") {
            let now = Date.now
            let upcoming = store.checkIns.filter { (now...now.addingTimeInterval(1800)).contains($0.due) }
            if upcoming.isEmpty { return "I have no check-ins scheduled for the next 30 minutes." }
            let list = upcoming.map { String(localized: "\($0.title) at \($0.due, format: .dateTime.hour().minute())") }.joined(separator: " · ")
            return "Here’s what’s coming up for me: \(list)."
        }
        if note.contains("what should i do now") || note.contains("what next") {
            if store.napStart != nil { return "My nap timer is running. You can finish it when I wake up." }
            if let routine = store.routine { return "Here’s the routine you saved for me: \(routine)" }
            return "Would you like to check my last feed, nap, or diaper change?"
        }
        if note.contains("name"), let name = store.profile.name, !name.isEmpty { return "My name is \(name)." }
        if note.contains("routine"), let routine = store.routine { return "Your saved routine is: \(routine)" }
        if note.contains("last") || note.contains("latest") {
            let kind = CareKind.allCases.first { note.contains($0.rawValue) }
            let asksAboutFeed = note.contains("feed") || note.contains("milk")
            if let entry = store.entries.first(where: { entry in
                if let kind { return entry.kind == kind }
                return !asksAboutFeed || entry.kind == .bottle || entry.kind == .nursing
            }) {
                if let amount = entry.amount {
                    return "Last matching entry: \(entry.kind.label), \(amount.formatted()) \(entry.unit.rawValue), \(entry.date, format: .dateTime.month().day().hour().minute())."
                } else {
                    return "Last matching entry: \(entry.kind.label), \(entry.date, format: .dateTime.month().day().hour().minute())."
                }
            } else {
                return "There’s no matching entry in History yet."
            }
        } else {
            return nil
        }
    }

    private var moreActions: some View {
        Group {
            CaptureAttachment { note in
                text = text.isEmpty ? note : text + "\n" + note
                inputFeedback = nil
                route = .type
            }
            action("Capture item", icon: "camera") { route = nil; beginCapture() }
            #if DEBUG
            action("Voice sample", icon: "waveform") { route = .sampleVoice }
            action("Sample bottle", icon: "drop") { tab = .track; route = nil; offer(.bottle) }
            action("Sample diaper", icon: "square.stack") { tab = .track; route = nil; offer(.diaper) }
            #endif
            action("Manual entry", icon: "plus") { route = .manual }
            action("Schedule check-in", icon: "calendar.badge.plus") {
                checkIn = AgreedCheckIn(id: UUID(), title: "", due: Date.now.addingTimeInterval(1800))
                inputFeedback = nil
                route = .checkIn
            }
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
            #if DEBUG && targetEnvironment(simulator)
            Button("Reset everything", role: .destructive) { confirmingReset = true }
                .frame(minHeight: 48)
                .alert("Reset everything on this simulator?", isPresented: $confirmingReset) {
                    Button("Clear simulator data", role: .destructive) {
                        do {
                            try store.resetSimulatorData()
                            cameraPaused = false
                            nightAppearance = false
                            showSuggestions = true
                            didReset()
                        } catch { inputFeedback = "Couldn’t reset this simulator. Try again." }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This clears baby details, photos, conversations, care records, routines, timers, and settings.")
                }
            if let inputFeedback { Text(inputFeedback) }
            #endif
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
        action("Name and chat photos", icon: "photo") { route = .personalization }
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
                .keyboardType(.decimalPad).monospacedDigit()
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
                try store.saveProfile(BabyProfile(name: store.profile.name, birthDate: birth, weight: weight, unit: profileUnit))
                deferredProfile = true
                route = nil
            } catch {
                inputFeedback = "Couldn’t save the details. Try again."
            }
        }
    }

    private func ledger(timeline: Bool) -> some View {
        let category = timeline ? $timelineCategory : $historyCategory
        let entries = store.entries.filter { category.wrappedValue == nil || $0.kind == category.wrappedValue }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !timeline { Text("History").font(.title.bold()).accessibilityAddTraits(.isHeader) }
                if timeline, let start = store.napStart {
                    card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nap timer running").font(.headline)
                            Text(start, style: .timer).monospacedDigit()
                            action("Finish nap", icon: "stop.fill") { finishNap(start) }
                        }
                    }
                }
                if timeline {
                    ForEach(store.checkIns) { check in
                        card {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(check.title).font(.headline)
                                Text(check.due, format: .dateTime.month().day().hour().minute()).monospacedDigit()
                                action("Complete check-in", icon: "checkmark") {
                                    perform("Check-in completed.") { try store.completeCheckIn(check.id) }
                                }
                            }
                        }
                    }
                }
                if !store.entries.isEmpty {
                    Picker("Category", selection: category) {
                        Text("All activities").tag(nil as CareKind?)
                        ForEach(CareKind.allCases) { Text($0.label).tag($0 as CareKind?) }
                    }.pickerStyle(.menu).frame(minHeight: 48).accessibilityIdentifier("careCategory")
                }
                if timeline && !entries.isEmpty { Text("Confirmed").font(.headline) }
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
                if entries.isEmpty && !store.entries.isEmpty { Text("No matching entries") }
                ForEach(entries) { entry in
                    card {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: entry.kind.icon).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.kind.label).font(.headline)
                                if let milk = entry.milk { Text(milk) }
                                entryDetail(entry)
                                if let offered = entry.amountOffered {
                                    Text("Offered \(offered.formatted()) \((entry.offeredUnit ?? entry.unit).rawValue)").monospacedDigit()
                                }
                                if let notes = entry.notes { Text(notes) }
                                Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute()).monospacedDigit()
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

    @ViewBuilder private var manualEntry: some View {
        let matches = CareKind.allCases.filter { activityQuery.isEmpty || String(localized: $0.label).localizedStandardContains(activityQuery) }
        TextField("Search activities", text: $activityQuery).textFieldStyle(.roundedBorder).frame(minHeight: 48)
        ForEach(matches) { kind in
            action(kind.label, icon: kind.icon) { openReview([CareEntry(kind: kind)]) }
        }
        if matches.isEmpty { Text("No matching activities") }
    }

    @State private var checkIn = AgreedCheckIn(id: UUID(), title: "", due: .now)
    @State private var activityQuery = ""
    @State private var timelineCategory: CareKind?
    @State private var historyCategory: CareKind?
    @State private var selectedDraft = 0

    private var review: some View {
        Group {
            if reviewMessageID != nil && !finishingNap {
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
            if reviewMessageID != nil, let bottle = correctionTarget {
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
                    try store.save(entries, finishingNap: finishingNap, fromMessage: reviewMessageID)
                    reviewMessageID = nil
                    feedback = drafts.count == 1 ? "Entry saved." : "\(drafts.count) entries saved."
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
            action("Done", icon: "checkmark", primary: true) { route = nil; collapsedReview = false }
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
                route = nil
                collapsedReview = false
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
                    .keyboardType(.decimalPad).monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 48)
                Picker("Unit", selection: entry.unit) {
                    ForEach(BottleUnit.allCases) { unit in Text(unit.rawValue).tag(unit) }
                }
                .frame(minHeight: 48)
                BottleDetailsButton(entry: entry)
            case .nursing:
                Picker("Side", selection: entry.side) {
                    Text("Unspecified").tag(nil as String?)
                    Text("Left").tag("left" as String?)
                    Text("Right").tag("right" as String?)
                }.frame(minHeight: 48)
                TextField("Duration in minutes", value: entry.nursingMinutes, format: .number)
                    .keyboardType(.numberPad).monospacedDigit().frame(minHeight: 48)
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
            Text("\(amount.formatted()) \(entry.unit.rawValue)").monospacedDigit()
        } else if entry.kind == .diaper {
            Text(entry.diaper.label)
        } else if let end = entry.end {
            Text(Duration.seconds(end.timeIntervalSince(entry.date)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)))
        }
        if let minutes = entry.nursingMinutes { Text(Duration.seconds(Double(minutes) * 60).formatted(.units(allowed: [.minutes]))).monospacedDigit() }
        if let side = entry.side { Text(side == "left" ? "Left" : "Right") }
    }

    private func title(for route: Route) -> LocalizedStringResource {
        switch route {
        case .checkIn: "Schedule check-in"
        case .type: "Describe care"
        case .manual: "Manual entry"
        case .editDraft: "Edit entry"
        case .correction: "Correct amount"
        case .more: "More actions"
        case .profile: "About your baby"
        case .sampleVoice: "Voice sample"
        case .personalization: "Name and chat photos"
        }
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
            if let minutes = entry.nursingMinutes, minutes <= 0 {
                inputFeedback = "Enter a duration greater than zero."
                return nil
            }
            if let end = entry.end, end < entry.date {
                selectedDraft = index
                inputFeedback = "Choose an end time after the start."
                return nil
            }
        }
        return entries
    }

    private func openReview(_ entries: [CareEntry], timer: Bool = false, messageID: UUID? = nil) {
        reviewMessageID = messageID
        tab = .track
        drafts = entries
        amountInputs = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            entry.amount.map { (entry.id, $0.formatted(.number.grouping(.never))) }
        })
        selectedDraft = 0
        finishingNap = timer
        inputFeedback = nil
        route = nil
        collapsedReview = false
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
