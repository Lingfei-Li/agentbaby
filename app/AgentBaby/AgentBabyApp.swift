import AVFoundation
import MetricKit
import SwiftUI

private let pine = Color(red: 23 / 255, green: 56 / 255, blue: 44 / 255)
private let leaf = Color(red: 216 / 255, green: 233 / 255, blue: 183 / 255)

@main
struct AgentBabyApp: App {
    private let replies: any PipReplyProvider

    init() {
        HealthDiagnostics.begin(.app).record(.launch)
        MXMetricManager.shared.add(NativeHealthMetrics.shared)
        CareTypography.install()
        _ = Account.amplifyConfigured
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-testUnavailableModel") {
            replies = UnavailablePipModel()
            return
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uiTesting"),
           ProcessInfo.processInfo.arguments.contains("-testObservabilityModel") {
            replies = ObservabilityTestModel()
            return
        }
        #endif
        replies = LocalPipModel()
    }

    var body: some Scene {
        WindowGroup {
            CareHomeRoot(replies: replies)
                .font(CareTypography.body)
                .modifier(KeyboardDismissal())
        }
    }
}

private struct CareHomeRoot: View {
    let replies: any PipReplyProvider
    @Environment(\.scenePhase) private var scene
    @AppStorage(AppPreference.nightAppearance.rawValue) private var forest = AppPreference.nightAppearance.defaultValue
    @AppStorage("completedSpeechWelcome") private var completedWelcome = false
    @State private var session = UUID()
    @State private var account = Account()
    @State private var speechPermissions = SpeechPermissions()
    @State private var continuedWithTyping = false
    #if DEBUG
    @State private var completedTestWelcome = false
    #endif

    var body: some View {
        Group {
            if showsWelcome {
                SpeechWelcome(permissions: speechPermissions, forest: forest) { choseTyping in
                    continuedWithTyping = choseTyping
                    finishWelcome()
                }
                .tint(forest ? leaf : pine)
            } else {
                CareHome(speechPermissions: speechPermissions, startsInTyping: continuedWithTyping,
                         replies: replies, account: account, didReset: { session = UUID() })
                    .id(session)
                    .task { await account.restoreSession() }
            }
        }
        .onChange(of: scene) { _, phase in
            if phase == .active { speechPermissions.refresh() }
        }
    }

    private var showsWelcome: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            return arguments.contains("-testSpeechWelcome") && !completedTestWelcome
        }
        #endif
        return !completedWelcome
    }

    private func finishWelcome() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            completedTestWelcome = true
            return
        }
        #endif
        completedWelcome = true
    }
}

struct SampleDataResetButton: View {
    let reset: () throws -> Void
    @State private var confirming = false
    @State private var status: LocalizedStringResource?

    var body: some View {
        Button("Reset to sample data", role: .destructive) { confirming = true }
            .frame(minHeight: 48)
            .alert("Replace local care with sample data?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Replace care data", role: .destructive) {
                    do {
                        try reset()
                        status = "Sample data restored."
                    } catch { status = "Couldn’t replace the care data. Try again." }
                }
            } message: {
                Text("This replaces care history, chat, reminders, handoffs, and the nap timer with sample data. Existing profile and account details are kept.")
            }
        if let status { Text(status) }
    }
}

private struct ComposerShell: ViewModifier {
    @Environment(\.colorScheme) private var appearance

    func body(content: Content) -> some View {
        let dark = appearance == .dark
        content.frame(maxWidth: 550)
            .background {
                Color.clear
                    .modifier(CareGlassSurface(
                        outline: Capsule(),
                        tint: dark ? Color(white: 0.38).opacity(0.20) : .white.opacity(0.20),
                        solidFill: Color(white: dark ? 0.16 : 0.93),
                        rim: .white.opacity(dark ? 0.47 : 0.72)
                    ))
                    .padding(.vertical, 2)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
    }
}

struct CareHome: View {
    let speechPermissions: SpeechPermissions
    let startsInTyping: Bool
    @Environment(\.openURL) private var openURL
    @State private var showingSpeechPermissionHelp = false
    let replies: any PipReplyProvider
    let account: Account
    let didReset: () -> Void
    @State private var confirmingReset = false
    @State private var profileName = ""
    @Environment(\.colorScheme) private var appearance
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var store: CareStore = {
        let store = CareStore()
        #if DEBUG
        let process = ProcessInfo.processInfo
        if process.arguments.contains("-uiTesting"), process.arguments.contains("-testChatHistory"),
           process.environment["RESET_CARE_TEST_DATA"] == "1", !store.hasChat {
            try? store.save([CareEntry(kind: .diaper)])
            try? store.appendChat((1...60).map { index in
                ChatLine(date: .now.addingTimeInterval(Double(index - 60) * 60), caregiver: index.isMultiple(of: 2),
                         text: "Saved conversation message \(index)", verifiedTrackingReply: true)
            })
        }
        #endif
        return store
    }()
    @State private var voice = VoiceCapture()
    @State private var route: Route?
    @State private var tab = Tab.track
    @State private var text = ""
    @State private var composerSelections: [String] = []
    @State private var composerSelectionText = ""
    @State private var drafts: [CareEntry] = []
    @State private var amountInputs: [UUID: String] = [:]
    @State private var correction = ""
    @State private var finishingNap = false
    @State private var feedback: LocalizedStringResource?
    @State private var inputFeedback: LocalizedStringResource?
    @State private var camera = LiveCamera()
    @AppStorage(AppPreference.cameraPaused.rawValue) private var cameraPaused = AppPreference.cameraPaused.defaultValue
    @FocusState private var composing: Bool
    @State private var composerTyping = false
    @State private var composerVoice = VoiceCapture()
    @State private var voiceTurn = ComposerVoiceTurn.idle
    @State private var composerVoiceLevels: [Double] = []
    @State private var composerVoiceMessage: LocalizedStringResource?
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
    @State private var replyObservation: ReplyObservation?

    private struct ReplyObservation {
        let row: UUID
        let span: HealthDiagnostics.Span
        var feedbackSeen = false
        var replySeen = false
    }
    @State private var editLine: ChatLine?
    @State private var revision = ""
    @State private var savingRevision = false
    @State private var editError: String?
    @State private var pendingProse: UUID?
    @State private var respondingTo: UUID?
    @State private var chatScrollTarget: ChatScrollTarget?
    @State private var reviewMessageID: UUID?
    @State private var collapsedReview = false
    @State private var routine = ""
    @State private var showingHistory = false
    @AppStorage(AppPreference.nightAppearance.rawValue) private var nightAppearance = AppPreference.nightAppearance.defaultValue
    @AppStorage(AppPreference.showSuggestions.rawValue) private var showSuggestions = AppPreference.showSuggestions.defaultValue
    #if DEBUG
    @AppStorage(AppPreference.llmInferenceModel) private var llmInferenceModel = AppPreference.LLMInferenceModel.localSmolLM2
    #endif
    private let starterMemories: [LocalizedStringResource] = [
        "Sam takes over the evening handoff.",
        "We keep spare diapers in the hallway basket.",
        "We sing the same lullaby before naps."
    ]
    private enum ComposerVoiceTurn { case idle, holding, finalizing }
    private enum Tab: Hashable { case track, timeline, memory, guide, settings }
    private enum ChatScrollTarget: Hashable { case message(UUID), bottom }
    private enum Route {
        case checkIn, type, manual, editDraft, correction, more, profile, personalization, sampleVoice
    }

    private var background: some View { ThemeBackdrop(forest: nightAppearance) }

    var body: some View {
        permissionAwareTabs
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                HealthDiagnostics.begin(.app).record(.memoryWarning)
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification), perform: audioInterrupted)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                HealthDiagnostics.begin(.app).record(.protectedData)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
                HealthDiagnostics.begin(.app).record(.protectedData, .unavailable)
            }
            .onChange(of: scene, initial: true, handleScene)
    }

    private var permissionAwareTabs: some View {
        presentedTabs
            .onAppear {
                if startsInTyping && speechPermissions.canSpeak { composerTyping = true }
            }
            .alert("Hold to talk needs permission", isPresented: $showingSpeechPermissionHelp) {
                if speechPermissions.needsSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } else if !speechPermissions.isRestricted {
                    Button("Enable voice input") { requestComposerPermissions() }
                }
                Button("Keep typing", role: .cancel) {}
            } message: {
                if speechPermissions.isRestricted {
                    Text("Speech Recognition is restricted on this iPhone. Ask a parent or device administrator to allow it, or keep typing.")
                } else if speechPermissions.needsSettings {
                    Text("In Settings, open AgentBaby and turn on Microphone and Speech Recognition. You can also manage both permissions under Privacy & Security.")
                } else {
                    Text("Allow Microphone and Speech Recognition to talk to Pip. You can keep typing without either permission.")
                }
            }
    }

    private func audioInterrupted(_ notification: Notification) {
        guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let kind = AVAudioSession.InterruptionType(rawValue: value) else { return }
        voice.observeInterruption(kind)
        composerVoice.observeInterruption(kind)
    }

    private func handleScene(_ previous: ScenePhase, _ phase: ScenePhase) {
        let span = HealthDiagnostics.begin(.app)
        switch phase {
        case .active: span.record(.active)
        case .inactive: span.record(.inactive)
        case .background: span.record(.background)
        @unknown default: break
        }
        guard previous != phase else { return }
        if phase != .active { cancelComposerVoice() }
        if phase == .background {
            endCapture()
            stopReply()
        } else if phase == .inactive && voice.recording {
            if capturing && !voice.transcript.isEmpty { captureBatch.hear(voice.transcript) }
            voice.stop(interrupted: true)
        } else if phase == .active && capturing && !voice.recording && voice.message == nil {
            voice.start()
        }
    }

    private var presentedTabs: some View {
        TabView(selection: Binding(get: { tab }, set: { destination in
            if capturing { endCapture() }
            tab = destination
        })) {
            captureHome
                .tabItem { Label("Chat", systemImage: "bubble.left") }
                .tag(Tab.track)
            timelinePage
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    sharedComposer.background { TimelineEdgeWash(edge: .bottom, strength: .controls) }
                }
                .tabItem { Label("Timeline", systemImage: "list.bullet") }.tag(Tab.timeline)
            tabPanel("Guide") {
                NavigationStack {
                    List {
                        Section("What would help right now?") {
                            Button { showingHistory = true } label: {
                                Label("See what happened last", systemImage: "clock.arrow.circlepath").frame(minHeight: 48)
                            }
                            Text(PipConversation.guidanceUnavailable)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("guideGuidanceAvailability")
                                .frame(minHeight: 48)
                        }
                    }
                    .scrollContentBackground(.hidden).background(background)
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(isPresented: $showingHistory) { historyPage }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { sharedComposer }
            .tabItem { Label("Guide", systemImage: "lightbulb") }.tag(Tab.guide)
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
                .safeAreaInset(edge: .bottom, spacing: 0) { sharedComposer }
                .tabItem { Label("Memory", systemImage: "book.closed") }.tag(Tab.memory)
            NavigationStack {
                VStack(spacing: 0) {
                    Form {
                        Section {
                            ThemePreferencePicker(forest: $nightAppearance)
                                .accessibilityIdentifier("themePicker")
                            Text(PipConversation.guidanceUnavailable)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("settingsGuidanceAvailability")
                                .frame(minHeight: 48)
                            Toggle("Show composer suggestions", isOn: $showSuggestions).frame(minHeight: 48)
                            Button("Baby details") { openProfile() }.frame(minHeight: 48)
                            NavigationLink("Account") {
                                AccountView(account: account)
                                    .safeAreaInset(edge: .bottom, spacing: 0) { sharedComposer }
                            }.frame(minHeight: 48)
                            #if DEBUG
                            NavigationLink("Developer") {
                                List {
                                    NavigationLink("LLM") {
                                        List {
                                            Section {
                                                InferenceModelPreferencePicker(model: $llmInferenceModel)
                                                    .accessibilityIdentifier("llmInferenceModelPicker")
                                            } footer: {
                                                Text("Pip chat currently uses the on-device model.")
                                            }
                                            NavigationLink("Tools") { PipCapabilityCatalogView(kind: .tools) }.frame(minHeight: 48)
                                            NavigationLink("Skills") { PipCapabilityCatalogView(kind: .skills) }.frame(minHeight: 48)
                                            NavigationLink("Traces") { PipTraceView() }.frame(minHeight: 48)
                                        }
                                        .navigationTitle("LLM")
                                        .modifier(ThemedPage())
                                        .developerCopyAll {
                                            [String(localized: llmInferenceModel.label),
                                             String(localized: "Pip chat currently uses the on-device model.")].joined(separator: "\n")
                                        }
                                    }.frame(minHeight: 48)
                                    NavigationLink("Developer Log") { DebugActivityView() }.frame(minHeight: 48)
                                    NavigationLink("API Testing") { DevAPITestView(account: account) }.frame(minHeight: 48)
                                    NavigationLink("Dev API") { DevPipView(account: account) }.frame(minHeight: 48)
                                    DataInspectorLinks(store: store, reset: resetSampleData, cameraPaused: $cameraPaused,
                                                       nightAppearance: $nightAppearance, showSuggestions: $showSuggestions,
                                                       llmInferenceModel: $llmInferenceModel)
                                    Section {
                                        SampleDataResetButton(reset: resetSampleData)
                                    }
                                }
                                .navigationTitle("Developer")
                                .modifier(ThemedPage())
                            }.frame(minHeight: 48)
                            #endif
                        } footer: {
                            SettingsVersionFooter()
                        }
                    }
                    .scrollContentBackground(.hidden)
                    sharedComposer
                }
                .background(background)
                .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }.tag(Tab.settings)
        }
        #if DEBUG
        .onChange(of: cameraPaused) { _, value in logPreference("cameraPaused", value) }
        .onChange(of: nightAppearance) { _, value in logPreference("nightAppearance", value) }
        .onChange(of: showSuggestions) { _, value in logPreference("showSuggestions", value) }
        #endif
        .onDisappear { cancelComposerVoice(); stopReply() }
        .preferredColorScheme(nightAppearance ? .dark : .light)
        .tint(nightAppearance ? leaf : pine)
        .sheet(isPresented: Binding(get: { route != nil }, set: { if !$0 { route = nil } })) {
            if let route {
                sheetContent(route)
            }
        }
        .sheet(item: $editLine) { line in
            NavigationStack {
                Form {
                    TextField("Message text", text: $revision, axis: .vertical)
                        .accessibilityLabel("Message text")
                        .accessibilityIdentifier("revisedMessage")
                        .lineLimit(2...8).disabled(savingRevision)
                    if let editError { Text(editError).accessibilityAddTraits(.updatesFrequently) }
                    if savingRevision { ProgressView("Pip is updating the message…") }
                }
                .navigationTitle("Edit message")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editLine = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save edit") { savingRevision = true }
                            .disabled(savingRevision || revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .task(id: savingRevision) {
                    if savingRevision { await replayMessage(line) }
                }
            }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $enteringAmount) {
            NavigationStack {
                Form {
                    TextField("Amount consumed", text: $amountText).keyboardType(.decimalPad)
                    Picker("Unit", selection: $amountUnit) {
                        ForEach(BottleUnit.allCases) { unit in Text(unit.rawValue).tag(unit) }
                    }
                    Toggle("Save as a template", isOn: $rememberAmount)
                    Button("Use amount") {
                        guard let amount = Decimal(string: amountText, locale: .current), amount > 0 else { return }
                        let label = amount.formatted() + " " + amountUnit.rawValue
                        if rememberAmount {
                            do { try store.saveAmountTemplate(label) }
                            catch { feedback = "Couldn’t save the amount template." }
                        }
                        if capturing { chooseVoiceChip(label) }
                        else { text = applying(label, to: text); showTypedComposer() }
                        enteringAmount = false
                    }.disabled((Decimal(string: amountText, locale: .current) ?? 0) <= 0)
                }.navigationTitle("Bottle amount")
                .toolbar { Button("Cancel") { enteringAmount = false } }
            }.presentationDetents([.medium])
        }
        .task(id: shouldPreview) {
            await camera.setVisible(shouldPreview)
        }
        .onChange(of: camera.suggestion) { _, kind in
            if shouldPreview, let kind, seenKinds.insert(kind).inserted { captureBatch.observe(kind) }
        }
        .onChange(of: tab) { _, selected in
            cancelComposerVoice()
            composing = false
            seenKinds.removeAll()
            if selected != .track {
                endCapture()
                reviewing = nil
            }
            if selected != .guide { showingHistory = false }
        }
        .onChange(of: route) { _, current in
            if current != nil { cancelComposerVoice() }
            if current != .manual { activityQuery = "" }
            if !capturing && current != .type && current != .correction { voice.stop() }
        }
        .onChange(of: voice.transcript) { _, transcript in
            guard !transcript.isEmpty else { return }
            if capturing, let chosenAmount,
               let heard = FeedAmount(CareParser.drafts(from: transcript)?.first(where: { $0.kind == .bottle })),
               heard != chosenAmount { disputedAmount = heard }
            if route == .type { text = transcript }
            if route == .correction { correction = transcript }
        }
        .onChange(of: voice.completedTurn) { _, _ in
            guard capturing, scene == .active else { return }
            if !voice.transcript.isEmpty { captureBatch.hear(voice.transcript) }
            voice.start()
        }
        .onChange(of: voice.level) { _, level in
            if capturing && voice.recording { levels = Array((levels + [level]).suffix(42)) }
        }
        .onChange(of: composerVoice.level) { _, level in
            if voiceTurn == .holding && composerVoice.recording {
                composerVoiceLevels = Array((composerVoiceLevels + [level]).suffix(42))
            }
        }
        .onChange(of: composerVoice.message) { _, message in
            if let message, voiceTurn != .idle { recoverComposerVoice(message) }
        }
    }

    @ViewBuilder private func tabPanel<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(CareTypography.largeTitle).padding(.horizontal, 20).padding(.vertical, 8)
            content().scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background)
    }

    private func sheetContent(_ current: Route) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch current {
                    case .checkIn:
                        TextField("Check-in name", text: $checkIn.title).frame(minHeight: 48)
                        DatePicker("Check-in time", selection: $checkIn.due, in: Date.now...).frame(minHeight: 48)
                        Text("This check-in appears on Timeline.").font(CareTypography.footnote)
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
                            voiceCue = sampleWords
                        }
                    case .personalization: ChatPersonalization(store: store) { profileName = store.profile.name ?? ""; route = .profile }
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

    #if DEBUG
    private func logPreference(_ key: String, _ value: Bool) {
        DebugActivity.shared.record(.storage, "Update preferences", ["key": key, "value": value])
    }
    #endif

    private var shouldPreview: Bool {
        capturing && scene == .active && route == nil && !cameraPaused && !composing
    }

    private var captureHome: some View {
        ZStack {
            ChatBackdrop(photos: capturing ? [] : store.photos, forest: nightAppearance)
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
                    if #available(iOS 26, *) {
                        conversationScroll(top: trackPromptHeight, bottom: geometry.safeAreaInsets.bottom)
                            .ignoresSafeArea(.container, edges: .bottom)
                            .safeAreaBar(edge: .top, spacing: 0) {
                                trackIdentity
                            }
                            .overlay(alignment: .top) {
                                trackPrompts(in: geometry)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trackPromptHeight = $0 }
                                    .padding(.top, trackIdentityHeight)
                            }
                    } else {
                        ZStack(alignment: .top) {
                            conversationScroll(
                                top: geometry.safeAreaInsets.top + trackHeaderHeight,
                                bottom: geometry.safeAreaInsets.bottom,
                                topFadeHeight: geometry.safeAreaInsets.top + trackIdentityHeight
                            )
                            .ignoresSafeArea(.container, edges: .vertical)

                            trackHeader(in: geometry)
                        }
                    }
                }
            }
        }
        .environment(\.colorScheme, nightAppearance || capturing || !store.photos.isEmpty ? .dark : .light)
        .foregroundStyle(Color.primary)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if capturing {
                VStack(spacing: 0) {
                    let words = voice.transcript.isEmpty ? voiceCue : voice.transcript
                    let labels = completionLabels(words, fallback: pendingCapture.entries.last?.kind)
                    if let chosenAmount, let disputedAmount {
                        Text("Which amount should I keep?").font(CareTypography.captionBold)
                        chips([chosenAmount.label, disputedAmount.label]) { chooseVoiceChip($0) }
                    } else if !labels.isEmpty {
                        chips(labels) { label in
                            if label == "Enter amount" { openAmountInput() } else { chooseVoiceChip(label) }
                        }
                    }
                    captureControls
                }
            }
            else if reviewing == nil && (drafts.isEmpty || collapsedReview) {
                sharedComposer
            }
        }
    }

    @ViewBuilder private func conversationScroll(top: CGFloat, bottom: CGFloat, topFadeHeight: CGFloat = 0) -> some View {
        let scroll = ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Color.clear.frame(height: top).accessibilityHidden(true)
                Spacer(minLength: store.hasChat ? 12 : 0)
                chatTurns
                if let reviewing {
                    CaptureReview(offer: reviewing) { entry in
                        try store.save([entry])
                        self.reviewing = nil
                        feedback = "Entry saved."
                    } discard: { self.reviewing = nil }
                    .environment(\.colorScheme, appearance)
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
                if let feedback, store.lastChatLine?.text != String(localized: feedback) {
                    TrackTurnRow(caregiver: false, timestamp: nil, forest: nightAppearance) { Text(feedback) }
                }
                Color.clear.frame(height: 1).id(ChatScrollTarget.bottom)
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
            .frame(maxWidth: 560, alignment: .topLeading).frame(maxWidth: .infinity)
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.frame(in: .named("trackHistory")).minY >= -72
            } action: { nearStart in
                if #unavailable(iOS 18), nearStart { loadOlderChat() }
            }
        }
        .coordinateSpace(name: "trackHistory")
        .contentMargins(.bottom, bottom, for: .scrollContent)
        .scrollPosition(id: $chatScrollTarget, anchor: .bottom)
        .accessibilityIdentifier("trackConversation")
        .onChange(of: store.lastChatLine?.id) { _, _ in chatScrollTarget = .bottom }
        .onChange(of: drafts.count) { _, _ in chatScrollTarget = .bottom }
        .onChange(of: reviewing?.id) { _, id in
            if id != nil { chatScrollTarget = .bottom }
        }
        .scrollDismissesKeyboard(.interactively)
        if #available(iOS 18, *) {
            let anchored = scroll.defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top <= 72
                } action: { _, nearStart in
                    if nearStart { loadOlderChat() }
                }
            if #available(iOS 26, *) {
                anchored.scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                anchored.mask { conversationFade(top: topFadeHeight) }
            }
        } else {
            scroll.defaultScrollAnchor(.bottom)
                .mask { conversationFade(top: topFadeHeight) }
        }
    }

    private func conversationFade(top: CGFloat) -> some View {
        GeometryReader { viewport in
            let endOfFade = min(top / max(1, viewport.size.height), 0.98)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: endOfFade),
                    .init(color: .black, location: 0.98),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func isVisibleChatLine(_ line: ChatLine) -> Bool {
        line.id == pendingProse || line.pendingEntries?.isEmpty == false || line.addEntry == true
            || PipConversation.trackingText(for: line)?.isEmpty == false || store.canUndo(receipt: line.id)
    }

    private func loadOlderChat() {
        guard tab == .track else { return }
        do { try store.loadOlderChat() }
        catch { feedback = "Couldn’t load older messages. Try again." }
    }

    @ViewBuilder private var chatTurns: some View {
        if store.hasOlderChat {
            Button("Load older messages") { loadOlderChat() }
                .font(CareTypography.footnote)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        if !store.hasOlderChat, store.calendarSample != nil {
            VStack(spacing: 10) {
                ForEach(SampleChatTurn.yesterday()) { turn in
                    TrackTurnRow(caregiver: turn.caregiver, timestamp: turn.caregiver ? nil : turn.date, forest: nightAppearance) {
                        TrackMessageText(text: turn.text)
                    }
                }
            }.accessibilityElement(children: .contain).accessibilityLabel("Sample conversation")
        }
        let lines = store.visibleChat.filter(isVisibleChatLine)
        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
            let next = lines.indices.contains(index + 1) ? lines[index + 1].date : nil
            let sharedTime = next.map { Calendar.current.isDate(line.date, equalTo: $0, toGranularity: .minute) } ?? false
            let row = chatRow(line, timestamp: sharedTime ? nil : line.date)
            Group {
                if let observation = replyObservation, observation.row == line.id {
                    row.modifier(ReplyRowObservation(
                        revision: observation.span.id, isPending: pendingProse == line.id, hasReply: !line.text.isEmpty,
                        onVisible: { observeReplyRow(line.id, pending: pendingProse == line.id, hasReply: !line.text.isEmpty) }
                    ))
                } else {
                    row
                }
            }.id(ChatScrollTarget.message(line.id))
        }
    }

    private func chatRow(_ line: ChatLine, timestamp: Date?) -> some View {
        TrackTurnRow(caregiver: line.caregiver, timestamp: timestamp, forest: nightAppearance) {
            if pendingProse == line.id {
                TrackMessageText(text: String(localized: "Pip is replying…"))
            } else if let safeText = PipConversation.trackingText(for: line) {
                TrackMessageText(text: safeText)
            } else if line.pendingEntries?.isEmpty == false {
                Text("Care draft ready for review.")
            } else if store.canUndo(receipt: line.id) {
                Text("Care log updated.")
            }
            if let pending = line.pendingEntries, line.id != reviewMessageID {
                chatAction("Review draft") { openReview(pending, messageID: line.id) }
            }
            if line.addEntry == true { chatAction("Add an entry") { route = .manual } }
            if let kind = line.offer, line.resolved != true {
                let item = CaptureOffer(kind: kind, time: line.date)
                bubbleActions {
                    chatAction(item.action) { resolve(line, item: item, accept: true) }
                        .accessibilityIdentifier("observation-" + kind.rawValue)
                    chatAction("Not now", primary: false) { resolve(line, item: item, accept: false) }
                }
            }
            if line.caregiver && store.wasMessageEdited(line.id) { Text("Edited").font(CareTypography.caption2) }
            if !line.caregiver && store.canUndo(receipt: line.id) {
                chatAction("Undo") { undoReceipt(line.id) }
                    .accessibilityIdentifier("Undo last log")
            }
        }.contextMenu {
            if line.caregiver {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = line.text }
                if store.canEditMessage(line.id) {
                    Button("Edit", systemImage: "pencil") {
                        revision = line.text
                        editError = nil
                        savingRevision = false
                        editLine = line
                    }
                }
            }
        }
    }

    @State private var trackHeaderHeight: CGFloat = 0
    @State private var trackIdentityHeight: CGFloat = 0
    @State private var trackPromptHeight: CGFloat = 0

    private var trackIdentity: some View {
        pipIdentity()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trackIdentityHeight = $0 }
    }

    private func trackHeader(in geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            trackIdentity
            trackPrompts(in: geometry)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trackHeaderHeight = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trackHeader")
    }

    @ViewBuilder private func trackPrompts(in geometry: GeometryProxy) -> some View {
        let prompts = promptStrip(width: geometry.size.width)
            .fixedSize(horizontal: false, vertical: true)
        if typeSize.isAccessibilitySize && (nextPromptKey != nil || showsProfilePrompt) {
            ViewThatFits(in: .vertical) {
                prompts
                ScrollView { prompts }
                    .accessibilityIdentifier("trackPromptOverflow")
            }
            .frame(maxHeight: max(0, geometry.size.height - trackIdentityHeight - 24), alignment: .top)
        } else {
            prompts
        }
    }

    private func pipIdentity() -> some View {
        PipIdentity(name: store.profile.name.flatMap { $0.isEmpty ? nil : $0 } ?? "agentbaby", listening: capturing, tight: nextPromptKey != nil && showsProfilePrompt)
            .frame(maxWidth: .infinity).padding(.vertical, capturing ? 4 : 2)
    }

    private struct FeedAmount: Equatable {
        let amount: Decimal
        let unit: BottleUnit
        var label: String { amount.formatted() + " " + unit.rawValue }
        init?(_ entry: CareEntry?) {
            guard let entry, let amount = entry.amount, amount > 0 else { return nil }
            self.amount = amount
            self.unit = entry.unit
        }
    }

    @State private var voiceCue = ""
    @State private var chosenAmount: FeedAmount?
    @State private var disputedAmount: FeedAmount?
    @State private var enteringAmount = false
    @State private var amountText = ""
    @State private var amountUnit = BottleUnit.ml
    @State private var rememberAmount = false

    private func chooseVoiceChip(_ label: String) {
        let words = voice.transcript.isEmpty ? voiceCue : voice.transcript
        let context = words.isEmpty ? captureBatch.entries.last?.kind.rawValue ?? "" : words
        let updated = applying(label, to: context)
        voiceCue = updated
        captureBatch.hear(updated)
        if let amount = FeedAmount(CareParser.drafts(from: label.replacingOccurrences(of: "Last recorded · ", with: ""))?.first) {
            chosenAmount = amount
            disputedAmount = nil
        }
        voice.stop()
        voice.start()
    }

    private var pendingCapture: CaptureBatch {
        var batch = captureBatch
        if !voice.transcript.isEmpty { batch.hear(voice.transcript) }
        if let chosenAmount, let index = batch.entries.firstIndex(where: { $0.kind == .bottle }) {
            batch.entries[index].amount = chosenAmount.amount
            batch.entries[index].unit = chosenAmount.unit
        }
        return batch
    }

    private var captureSession: some View {
        VStack(spacing: 8) {
            pipIdentity()
            bubble { Text("Speak or show me a care item. I’ll pick out the details for you to confirm.").font(CareTypography.headline) }
            Text(cameraLabel).font(CareTypography.caption)
            ViewThatFits(in: .horizontal) {
                HStack { captureRecoveryActions }
                VStack { captureRecoveryActions }
            }
            Spacer()
            ScrollView {
                if !pendingCapture.entries.isEmpty {
                    bubble {
                        Text("Ready to log?").font(CareTypography.caption)
                        ForEach(pendingCapture.entries) { entry in
                            HStack {
                                Text(entry.milk ?? String(localized: entry.kind.label)).font(CareTypography.headline)
                                entryDetail(entry)
                            }
                        }
                        action("Confirm", icon: "checkmark", primary: true, action: saveCapture).disabled(disputedAmount != nil)
                    }
                }
                if let feedback { Text(feedback) }
                if !store.undoIDs.isEmpty { undoAction }
            }.defaultScrollAnchor(.bottom).frame(maxHeight: 210)
        }.padding(.horizontal, 16)
    }

    private var undoAction: some View {
        action("Undo last log", icon: "arrow.uturn.backward") {
            undoReceipt()
        }
    }

    private var captureControls: some View {
        HStack {
            composerButton("Exit multimodal mode", icon: "arrow.backward", primary: true, action: endCapture)
            if voice.recording {
                Text("Listening").font(CareTypography.caption)
                MicWave(levels: levels)
            } else {
                if voice.starting {
                    ProgressView()
                    Text("Starting microphone…").font(CareTypography.caption)
                } else {
                    Text(voice.message ?? "Microphone paused.").font(CareTypography.caption)
                    Button {
                        voice.start()
                    } label: {
                        Text("Retry").frame(minWidth: 48, minHeight: 48).contentShape(.rect)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.trailing, 14).foregroundStyle(.white)
        .modifier(ComposerShell())
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var captureRecoveryActions: some View {
        action("Type instead", icon: "keyboard") { recoverCapture(typing: true) }
            .accessibilityIdentifier("captureTypeInstead")
        action("Manual entry", icon: "square.and.pencil") { recoverCapture(typing: false) }
            .accessibilityIdentifier("captureManualEntry")
    }

    private func recoverCapture(typing: Bool) {
        let entries = pendingCapture.entries
        let words = voice.transcript.isEmpty ? voiceCue : voice.transcript
        endCapture()
        if !words.isEmpty {
            text = text.isEmpty || text == words ? words : text + "\n" + words
        }
        if !entries.isEmpty {
            openReview(entries)
            if typing {
                composerTyping = true
                route = .editDraft
            }
        } else if typing {
            showTypedComposer()
        } else {
            route = .manual
        }
    }

    private func beginCapture() {
        cancelComposerVoice()
        stopReply()
        tab = .track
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
        voiceCue = ""
        chosenAmount = nil
        disputedAmount = nil
        levels.removeAll()
    }

    private func saveCapture() {
        let pending = pendingCapture.entries
        guard !pending.isEmpty, disputedAmount == nil else { return }
        do {
            try store.save(pending)
            voice.stop()
            captureBatch = CaptureBatch()
            voiceCue = ""
            chosenAmount = nil
            disputedAmount = nil
            voice.start()
            feedback = "Entry saved."
        } catch { feedback = "Couldn’t save. Your draft is still here." }
    }

    private var reviewingCare: Bool { reviewing != nil || (!drafts.isEmpty && !collapsedReview) }

    private var nextPromptKey: String? {
        guard showSuggestions, !reviewingCare else { return nil }
        let key: String
        if let start = store.napStart {
            key = "nap-\(start.timeIntervalSinceReferenceDate)"
        } else if let latest = store.entries.first, (0..<86_400).contains(Date.now.timeIntervalSince(latest.date)) {
            key = latest.id.uuidString
        } else { return nil }
        return key == store.hiddenSuggestion ? nil : key
    }

    private var showsProfilePrompt: Bool {
        !reviewingCare && !deferredProfile && store.showProfilePrompt && !store.unavailable
    }

    @ViewBuilder private func promptStrip(width: CGFloat) -> some View {
        let next = nextPromptKey
        let profile = showsProfilePrompt
        if let next, profile {
            // Leading margin + first card + gap leaves 10 points of card two.
            let cardWidth = max(1, width - 16 - 8 - 10)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    nextPrompt(next).frame(width: cardWidth)
                    profilePrompt.frame(width: cardWidth)
                        .accessibilityElement(children: .contain).accessibilityIdentifier("profilePromptCard")
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .accessibilityIdentifier("trackPromptCarousel")
        } else if let next {
            nextPrompt(next).padding(.horizontal, 16)
        } else if profile {
            profilePrompt.padding(.horizontal, 16)
        }
    }

    private func nextPrompt(_ key: String) -> some View {
        card(onPreview: true) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Next up").font(CareTypography.captionBold)
                if let start = store.napStart {
                    Text("Nap timer running").font(CareTypography.headline)
                    HStack {
                        Text("Started at \(start, format: .dateTime.hour().minute()).")
                        Text(start, style: .timer).monospacedDigit()
                    }
                } else if let latest = store.entries.first {
                    Text("Catch up on care").font(CareTypography.headline)
                    Text("Your last entry was at \(latest.date, format: .dateTime.hour().minute()).")
                }
                bubbleActions {
                    if let start = store.napStart {
                        chatAction("Finish nap") { finishNap(start) }
                    } else {
                        chatAction("View handoff") { openHandoff(key) }
                    }
                    chatAction("Dismiss", primary: false) { dismissSuggestion(key) }
                }
            }
        }
    }

    private var profilePrompt: some View {
            bubble {
                VStack(alignment: .leading, spacing: 8) {
                    if store.profile.birthDate == nil && (store.profile.name?.isEmpty ?? true) {
                        Text("When you have a moment, add my name and birth date.")
                    } else if store.profile.birthDate == nil {
                        Text("When you have a moment, add my birth date.")
                    } else {
                        Text("When you have a moment, add my name.")
                    }
                    bubbleActions {
                        link("Add details") { openProfile(missingOnly: true) }
                        chatAction("Later", primary: false) { deferredProfile = true }
                    }
                }
            }
    }

    private func bubble<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2, content: content)
            .font(CareTypography.body).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(TrackBubbleSurface())
            .modifier(CareReviewStyle())
    }

    private func bubbleActions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        return layout { content() }
    }

    private func chatAction(_ title: LocalizedStringResource, primary: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(CareTypography.subheadlineBold).underline(primary).frame(minWidth: 48, minHeight: 48, alignment: .leading)
                .contentShape(.rect)
        }.buttonStyle(.plain)
    }

    private func link(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(CareTypography.headline).underline()
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(.rect)
        }.buttonStyle(.plain)
    }

    private func offer(_ kind: CareKind) {
        do {
            guard try !store.hasUnresolvedOffer(kind) else { return }
            let item = CaptureOffer(kind: kind)
            try store.appendChat([ChatLine(caregiver: false, text: String(localized: item.message), offer: kind)])
        } catch { feedback = "Couldn’t update your care log. Try again." }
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

    private var sharedComposer: some View {
        VStack(spacing: 0) {
            if voiceTurn != .idle { composerVoicePreview }
            if let composerVoiceMessage {
                Text(composerVoiceMessage).font(CareTypography.caption)
                    .padding(.horizontal, 16)
            }
            if showSuggestions {
                suggestions.background { KeyboardDismissalExclusion() }
            }
            composer
        }
    }

    private var composerVoicePreview: some View {
        TrackTurnRow(caregiver: true, timestamp: nil, forest: nightAppearance) {
            if composerVoice.transcript.isEmpty {
                Text(voiceTurn == .finalizing ? "Finishing…" : "Listening…")
                    .font(CareTypography.caption)
                if composerVoice.recording && !composerVoiceLevels.isEmpty {
                    MicWave(levels: composerVoiceLevels, color: pine)
                        .frame(width: 110)
                }
            } else {
                TrackMessageText(text: composerVoice.transcript)
            }
        }
        .padding(.horizontal, 16)
        .accessibilityIdentifier("composerVoicePreview")
    }

    private var composer: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    composerInput
                    HStack(spacing: 4) {
                        composerButton("More actions", icon: "plus", action: openMore)
                        Spacer(minLength: 0)
                        composerModeButton
                        composerActions
                    }
                }
            } else {
                HStack(spacing: 4) {
                    composerButton("More actions", icon: "plus", action: openMore)
                    composerInput
                    composerModeButton
                    composerActions
                }
            }
        }
        .modifier(ComposerShell())
    }

    private var composerActions: some View {
        composerButton("Start multimodal mode", icon: "sparkle", primary: true, action: beginCapture)
    }

    private var composerModeButton: some View {
        composerButton(
            usesTypedComposer ? "Switch to hold to talk" : "Type a message",
            icon: usesTypedComposer ? "mic" : "keyboard"
        ) {
            if usesTypedComposer { switchToHoldToTalk() }
            else { showTypedComposer() }
        }
        .accessibilityIdentifier("composerMode")
        .background { KeyboardDismissalExclusion() }
    }

    private var usesTypedComposer: Bool { composerTyping || !speechPermissions.canSpeak }

    @ViewBuilder private var composerInput: some View {
        if usesTypedComposer {
            composerField
        } else {
            Text(voiceTurn == .idle ? "Hold to talk" : voiceTurn == .holding ? "Listening…" : "Finishing…")
                .font(CareTypography.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityHidden(true)
                .overlay {
                    HoldToTalkGesture(
                        isHolding: voiceTurn == .holding,
                        begin: beginComposerVoice,
                        release: releaseComposerVoice,
                        cancel: cancelComposerVoice
                    )
                }
        }
    }

    private func switchToHoldToTalk() {
        composing = false
        composerTyping = false
        composerVoiceMessage = nil
        speechPermissions.refresh()
        showingSpeechPermissionHelp = !speechPermissions.canSpeak
    }

    private func requestComposerPermissions() {
        Task {
            await speechPermissions.request()
            showingSpeechPermissionHelp = speechPermissions.needsSettings || speechPermissions.isRestricted
        }
    }

    private func showTypedComposer() {
        cancelComposerVoice()
        composerTyping = true
        composing = true
    }

    private func beginComposerVoice() {
        guard voiceTurn == .idle, scene == .active, route == nil else { return }
        speechPermissions.refresh()
        guard speechPermissions.canSpeak else {
            showingSpeechPermissionHelp = true
            return
        }
        stopReply()
        composerVoiceMessage = nil
        composerVoiceLevels.removeAll()
        voiceTurn = .holding
        composerVoice.start(holdToTalk: true)
    }

    private func releaseComposerVoice() {
        guard voiceTurn == .holding else { return }
        voiceTurn = .finalizing
        composerVoice.finishUtterance { transcript in
            if let message = composerVoice.message {
                recoverComposerVoice(message)
                return
            }
            voiceTurn = .idle
            composerVoiceLevels.removeAll()
            if let transcript, !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sendMessage(transcript)
            }
        }
    }

    private func cancelComposerVoice() {
        guard voiceTurn != .idle else { return }
        voiceTurn = .idle
        composerVoice.stop()
        composerVoiceLevels.removeAll()
    }

    private func recoverComposerVoice(_ message: LocalizedStringResource) {
        let partial = composerVoice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        composerVoiceMessage = message
        if partial.isEmpty && composerVoice.retryableFailure {
            cancelComposerVoice()
        } else {
            if !partial.isEmpty { text = text.isEmpty ? partial : text + " " + partial }
            showTypedComposer()
        }
    }

    private var composerField: some View {
        TextField("ask or log anything", text: Binding(get: { text }, set: { voice.stop(); stopReply(); text = $0 }), prompt: Text("ask or log anything")
            .font(CareTypography.body)
            .foregroundStyle(appearance == .dark ? Color(white: 0.81) : Color(red: 0.36, green: 0.30, blue: 0.43)))
            .font(CareTypography.body)
            .multilineTextAlignment(text.isEmpty ? .center : .leading)
            .accessibilityLabel("Type a care note")
            .accessibilityIdentifier("homeNote")
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 6)
            .autocorrectionDisabled()
            .focused($composing)
            .submitLabel(.send)
            .onSubmit(submitNote)
    }

    private func composerButton(_ title: LocalizedStringResource, icon: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        let ink = nightAppearance ? pine : Color(red: 0.21, green: 0.14, blue: 0.28)
        let accent = nightAppearance ? leaf : Color(red: 0.85, green: 0.77, blue: 0.95)
        return Button(action: action) {
            Image(systemName: icon)
                .font(CareTypography.headline)
                .frame(width: 40, height: 40)
                .foregroundStyle(primary ? ink : Color.primary)
                .background(primary ? accent : .clear, in: .circle)
                .frame(width: 48, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    private func openMore() {
        composing = false
        route = .more
    }

    private func completionLabels(_ input: String, fallback: CareKind? = nil) -> [String] {
        let words = input.lowercased()
        let cue = words.matches(of: /\b(diaper|nappy|feed|feeding|breed|bottle|breast|nursing|formula)\b/).last.map { String($0.1) }
        switch cue ?? fallback?.rawValue {
        case "breed": return ["Did you mean feed?"]
        case "diaper", "nappy":
            return words.contains(/\b(wet|dirty|both|mixed|dry)\b/) ? [] : ["Wet", "Dirty", "Both", "Dry check"]
        case "feed", "feeding": return ["Breast", "Bottle"]
        case "breast", "nursing": return words.contains(/\b(left|right)\b/) ? [] : ["Left", "Right"]
        case "formula", "bottle":
            guard !words.contains(/\d\s*(ml|oz)/) else { return [] }
            var options = ["Enter amount"]
            if let template = store.savedBottleAmount { options.append(template) }
            if let last = store.entries.first(where: { $0.kind == .bottle && $0.amount != nil }), let amount = last.amount {
                options.append("Last recorded · " + amount.formatted() + " " + last.unit.rawValue)
            }
            return options
        default: return []
        }
    }

    private func applying(_ chip: String, to words: String) -> String {
        if chip == "Did you mean feed?" {
            return words.replacingOccurrences(of: #"(?i)\bbreed\b"#, with: "feed", options: .regularExpression)
        }
        let value = chip.replacingOccurrences(of: "Last recorded · ", with: "")
        return [words, value].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func chips(_ labels: [String], choose: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(labels, id: \.self) { label in
                    Button {
                        choose(label)
                    } label: {
                        Text(label)
                            .font(CareTypography.body)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 44)
                            .background(.regularMaterial, in: .capsule)
                            .frame(minWidth: 48, minHeight: 48)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("suggest-" + label)
                }
            }.padding(.horizontal, 12)
        }.scrollIndicators(.hidden)
    }

    @ViewBuilder private var suggestions: some View {
        let words = voiceTurn == .holding ? composerVoice.transcript : text
        let isDetail = !words.isEmpty
        let labels = isDetail ? completionLabels(words) : voiceTurn == .idle ? recommendations : []
        if !labels.isEmpty {
            chips(labels) { label in
                if voiceTurn == .holding && !words.isEmpty {
                    text = text.isEmpty ? words : text + " " + words
                }
                showTypedComposer()
                if label == "Enter amount" {
                    openAmountInput()
                } else {
                    if text != composerSelectionText { composerSelections = [] }
                    if !text.isEmpty { text = applying(label, to: text) }
                    else { text = label }
                    composerSelections.append(label)
                    composerSelectionText = text
                }
            }
        }
    }

    private func openAmountInput() {
        amountText = ""
        amountUnit = .ml
        rememberAmount = false
        enteringAmount = true
    }

    private var recommendations: [String] {
        if store.napStart != nil { return ["When was my last nap?", "What happened last?"] }
        if !store.checkIns.isEmpty { return ["What’s in the next 30 minutes?", "What happened last?", "What do you remember?"] }
        if let kind = store.entries.first?.kind, [.nursing, .bottle].contains(kind) {
            return ["When was my last feed?", "Log a feed", "What’s in the next 30 minutes?"]
        }
        return ["Log a feed", "Log a diaper", "What happened last?"]
    }

    private func submitNote() {
        composerVoiceMessage = nil
        sendMessage(text, clearComposer: true)
    }

    private func sendMessage(_ message: String, clearComposer: Bool = false) {
        composing = false
        voice.stop()
        let submitted = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitted.isEmpty else { return }
        tab = .track
        stopReply()
        let span = HealthDiagnostics.begin(.turn)
        span.record(.submit, .started)
        let line = ChatLine(caregiver: true, text: submitted)
        let placeholder = ChatLine(caregiver: false, text: "")
        let request: PipRequest
        do {
            request = try HealthDiagnostics.$turn.withValue(span) {
                let prior = PipConversation.trackingContext(try store.recentChat(limit: 6))
                try store.beginMessage(line, reply: placeholder)
                return PipRequest(conversation: prior + [.init(role: .caregiver, text: String(submitted.prefix(1200)))],
                                  lastEntryKind: store.lastChatEntry?.kind,
                                  composerSelections: submitted == composerSelectionText ? composerSelections : [])
            }
        } catch {
            span.record(.finished, .failed, failure: CareDatabase.diagnosticFailure(error))
            feedback = "Couldn’t send your message. Try again."
            return
        }
        if clearComposer { text = ""; composerSelections = []; composerSelectionText = "" }
        feedback = nil
        inputFeedback = nil
        tab = .track
        route = nil
        respondingTo = placeholder.id
        pendingProse = placeholder.id
        replyObservation = .init(row: placeholder.id, span: span)
        responseTask = Task {
            await HealthDiagnostics.$turn.withValue(span) {
                defer { if respondingTo == placeholder.id { respondingTo = nil; pendingProse = nil } }
                do {
                    let validationStart = ContinuousClock.now
                    if let message = PipConversation.localTrackingResponse(to: submitted, store: store, now: line.date) {
                        try Task.checkCancellation()
                        guard respondingTo == placeholder.id else { return }
                        span.record(.validation, since: validationStart)
                        try store.updateReply(placeholder.id, text: message, agentAction: "localTrackingReply", verifiedTrackingReply: true)
                        span.record(.finished)
                        return
                    }
                    let result = try await replies.tracedReply(to: request, id: placeholder.id, source: "Chat")
                    guard !Task.isCancelled, respondingTo == placeholder.id else {
                        span.record(.provider, .discarded)
                        finishTrace(placeholder.id, outcome: .discarded)
                        return
                    }
                    try PipConversation.finish(result, in: store, line: line, replyID: placeholder.id)
                    finishTrace(placeholder.id, outcome: .completed, replyID: placeholder.id)
                    span.record(.finished)
                } catch {
                    guard !Task.isCancelled, respondingTo == placeholder.id else {
                        span.record(.provider, .discarded)
                        finishTrace(placeholder.id, outcome: .discarded, error: error)
                        return
                    }
                    do { try PipConversation.fail(in: store, replyID: placeholder.id) }
                    catch { feedback = "Couldn’t send your message. Try again." }
                    finishTrace(placeholder.id, outcome: .failed, replyID: placeholder.id, error: error)
                    span.record(.finished, .failed, failure: CareDatabase.diagnosticFailure(error))
                }
            }
        }
    }

    @MainActor private func replayMessage(_ line: ChatLine) async {
        let revised = revision.trimmingCharacters(in: .whitespacesAndNewlines)
        guard revised != line.text else { editLine = nil; return }
        defer { if editLine?.id == line.id { savingRevision = false } }
        let traceID = UUID()
        let span = HealthDiagnostics.begin(.replay)
        span.record(.submit, .started)
        await HealthDiagnostics.$turn.withValue(span) {
            do {
                let edit = try store.prepareEdit(line.id)
                let prior = PipConversation.trackingContext(try store.recentChat(limit: 6, before: line.id))
                let request = PipRequest(conversation: prior + [.init(role: .caregiver, text: String(revised.prefix(1200)))],
                                         lastEntryKind: edit.previousEntry?.kind)
                let validationStart = ContinuousClock.now
                if let message = PipConversation.localTrackingResponse(to: revised, store: store, entries: edit.entries, now: edit.submittedAt) {
                    try Task.checkCancellation()
                    guard editLine?.id == line.id else { return }
                    span.record(.validation, since: validationStart)
                    try store.commitEdit(edit, text: revised, entries: [], reply: message, agentAction: "localTrackingReply",
                                         verifiedTrackingReply: true)
                    replyObservation = .init(row: edit.replyID, span: span)
                    span.record(.finished)
                    editLine = nil
                    return
                }
                let result = try await replies.tracedReply(to: request, id: traceID, source: "Message edit")
                guard !Task.isCancelled, editLine?.id == line.id else {
                    span.record(.finished, Task.isCancelled ? .cancelled : .discarded)
                    finishTrace(traceID, outcome: .discarded)
                    return
                }
                let outcome = try PipConversation.interpret(result, store: store, submitted: revised, previous: edit.previousEntry,
                                            now: edit.submittedAt, lookupEntries: edit.entries)
                try store.commitEdit(edit, text: revised, entries: outcome.entries, reply: outcome.message, agentAction: result.actionName,
                                     verifiedTrackingReply: true)
                replyObservation = .init(row: edit.replyID, span: span)
                finishTrace(traceID, outcome: .completed, replyID: edit.replyID)
                span.record(.finished)
                editLine = nil
            } catch {
                guard !Task.isCancelled, editLine?.id == line.id else {
                    span.record(.finished, Task.isCancelled ? .cancelled : .discarded)
                    finishTrace(traceID, outcome: .discarded, error: error)
                    return
                }
                span.record(.finished, .failed, failure: CareDatabase.diagnosticFailure(error))
                finishTrace(traceID, outcome: .failed, error: error)
                editError = (error as? LocalizedError)?.errorDescription ?? "Couldn’t apply the edit. Your original message and records are still here."
            }
        }
    }

    private func observeReplyRow(_ id: UUID, pending: Bool, hasReply: Bool) {
        guard tab == .track, scene == .active, var observation = replyObservation, observation.row == id else { return }
        if pending, !observation.feedbackSeen {
            observation.span.record(.feedbackRow)
            observation.feedbackSeen = true
        } else if !pending, hasReply, !observation.replySeen {
            observation.span.record(.replyRow)
            observation.replySeen = true
        } else {
            return
        }
        replyObservation = observation
    }

    private func finishTrace(_ id: UUID, outcome: PipTraceOutcome, replyID: UUID? = nil, error: Error? = nil) {
        #if DEBUG
        let reply = replyID.flatMap { id in store.chatLine(id)?.text }
        PipTraceLog.shared.finish(id, outcome: outcome, visibleReply: reply, error: error)
        #endif
    }

    private func stopReply() {
        if let row = respondingTo, replyObservation?.row == row {
            replyObservation?.span.record(.finished, .cancelled)
            replyObservation = nil
        }
        responseTask?.cancel()
        responseTask = nil
        pendingProse = nil
        respondingTo = nil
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
                            clearDetailedDiagnostics()
                            stopReply()
                            cameraPaused = false
                            nightAppearance = AppPreference.nightAppearance.defaultValue
                            showSuggestions = true
                            llmInferenceModel = .localSmolLM2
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
        profileName = profile.name ?? ""
        profileBirth = profile.birthDate.flatMap { Calendar(identifier: .gregorian).date(from: $0) }
        profileWeight = profile.weight?.formatted(.number.grouping(.never)) ?? ""
        profileUnit = profile.unit
        inputFeedback = nil
        route = .profile
    }

    @ViewBuilder private var profileEditor: some View {
        Text("Add the details you know. You can update them later.").foregroundStyle(.secondary)
        if !missingDetailsOnly || (store.profile.name?.isEmpty ?? true) {
            TextField("Baby name", text: $profileName).textFieldStyle(.roundedBorder).frame(minHeight: 48)
        }
        if !missingDetailsOnly { action("Name and chat photos", icon: "photo") { route = .personalization } }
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
        if !missingDetailsOnly {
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
                try store.saveProfile(BabyProfile(name: profileName.trimmingCharacters(in: .whitespacesAndNewlines), birthDate: birth, weight: weight, unit: profileUnit))
                deferredProfile = true
                route = nil
            } catch {
                inputFeedback = "Couldn’t save the details. Try again."
            }
        }
    }

    @State private var calendarSession = UUID()
    @State private var calendarDate = Date.now
    @State private var selectedSnapshot: HandoffSnapshot?

    private func openHandoff(_ key: String) {
        do {
            let snapshot = try store.openHandoff(source: key)
            calendarSession = UUID()
            calendarDate = snapshot.date
            tab = .timeline
            selectedSnapshot = snapshot
        } catch { feedback = "Couldn’t update your care log. Try again." }
    }

    private func resetSampleData() throws {
        try store.resetToSampleData()
        #if DEBUG
        clearDetailedDiagnostics()
        #endif
        chatScrollTarget = nil
        stopReply()
        endCapture()
        reviewing = nil
        reviewMessageID = nil
        drafts = []
        text = ""
        composerSelections = []
        feedback = nil
        selectedSnapshot = nil
        calendarSession = UUID()
        calendarDate = .now
    }

    #if DEBUG
    private func clearDetailedDiagnostics() {
        PipTraceLog.shared.clear()
        DebugActivity.shared.clear()
    }
    #endif

    private var timelinePage: some View {
        let sample = store.calendarSample
        return VStack(spacing: 0) {
            if store.unavailable { Text("Care history is unavailable on this device.") }
            if let start = store.napStart {
                HStack {
                    Text("Nap timer running").font(CareTypography.headline)
                    Text(start, style: .timer).monospacedDigit()
                    Spacer()
                    action("Finish nap", icon: "stop.fill") { finishNap(start) }
                }.padding(.horizontal)
            }
            CareCalendar(date: $calendarDate, entries: sample?.entries ?? store.entries, recentlySaved: store.undoIDs,
                         checkIns: sample?.checkIns ?? store.checkIns, handoffs: sample?.handoffs ?? store.handoffs,
                         openHandoff: { selectedSnapshot = $0 },
                         completeCheckIn: { check in perform("Check-in completed.") { try store.completeCheckIn(check.id) } })
                .id(calendarSession)
        }
        .background(background)
        .sheet(item: $selectedSnapshot) { snapshot in
            NavigationStack {
                List {
                    Text(snapshot.author + " · " + snapshot.date.formatted())
                    if snapshot.isSample == true { Text("Sample event") }
                    if let note = snapshot.note { Text(note) }
                    ForEach(snapshot.entries) { entry in
                        VStack(alignment: .leading) { Text(entry.kind.label).font(CareTypography.headline); entryDetail(entry); Text(entry.date.formatted()) }
                    }
                    if let start = snapshot.napStart { Text("Nap started \(start.formatted())") }
                    if let routine = snapshot.routine { Text(routine) }
                    Section("Scheduled check-ins") {
                        if snapshot.checkIns.isEmpty { Text("None scheduled") }
                        ForEach(snapshot.checkIns) { check in Text(check.title + " · " + check.due.formatted()) }
                    }
                }.accessibilityIdentifier("handoffSnapshotDetails")
                .modifier(ThemedPage())
                .navigationTitle("Caregiver handoff")
                .toolbar { Button("Done") { selectedSnapshot = nil } }
            }
        }
    }

    private var historyPage: some View {
        let entries = store.entries.filter { historyCategory == nil || $0.kind == historyCategory }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("History").font(CareTypography.title).accessibilityAddTraits(.isHeader)
                if !store.entries.isEmpty {
                    Picker("Category", selection: $historyCategory) {
                        Text("All activities").tag(nil as CareKind?)
                        ForEach(CareKind.allCases) { Text($0.label).tag($0 as CareKind?) }
                    }.pickerStyle(.menu).frame(minHeight: 48).accessibilityIdentifier("careCategory")
                }
                if store.unavailable { Text("Care history is unavailable on this device.").foregroundStyle(.secondary) }
                if let feedback { Text(feedback).accessibilityAddTraits(.updatesFrequently) }
                if !store.undoIDs.isEmpty {
                    action("Undo last log", icon: "arrow.uturn.backward") {
                        undoReceipt()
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
                                Text(entry.kind.label).font(CareTypography.headline)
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
                Label("Listening", systemImage: "waveform").font(CareTypography.headline)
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
                action("Tap to talk", icon: "mic") { stopReply(); voice.start() }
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
                    stopReply()
                    openCorrection(for: bottle)
                    voice.start()
                }
            }
            if let inputFeedback { Text(inputFeedback).foregroundStyle(CareReviewPalette.error) }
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
                        Text(entry.kind.label).font(CareTypography.headline)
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
                .padding(16)
                .background(Color(red: 251 / 255, green: 251 / 255, blue: 245 / 255), in: .rect(cornerRadius: 20))
                .modifier(CareReviewStyle())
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
            Text(entry.wrappedValue.kind.label).font(CareTypography.title2).accessibilityAddTraits(.isHeader)
            DatePicker("Occurred", selection: entry.date).frame(minHeight: 48)
            switch entry.wrappedValue.kind {
            case .bottle:
                let id = entry.wrappedValue.id
                Text("Amount consumed").font(CareTypography.captionBold)
                TextField("Amount", text: Binding(get: { amountInputs[id, default: ""] }, set: { amountInputs[id] = $0 }),
                          prompt: Text("Optional").foregroundStyle(CareReviewPalette.secondary))
                    .accessibilityLabel("Amount")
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
        if let side = entry.side { Text(side.prefix(1).uppercased() + side.dropFirst()) }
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

    private func undoReceipt(_ id: UUID? = nil) {
        do {
            try store.undo(receipt: id)
            feedback = nil
        } catch { feedback = "Couldn’t update your care log. Try again." }
    }

    private func perform(_ success: LocalizedStringResource, operation: () throws -> Void) {
        do {
            try operation()
            if store.lastChatLine?.text != String(localized: success) {
                try? store.appendChat([ChatLine(caregiver: false, text: String(localized: success), verifiedTrackingReply: true)])
            }
            feedback = success
        } catch {
            feedback = "Couldn’t update your care log. Try again."
        }
    }

    private func card<Content: View>(onPreview: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        let surface = onPreview ? (nightAppearance || !store.photos.isEmpty ? Color(red: 0.15, green: 0.23, blue: 0.20) : Color(white: 0.98))
            : (appearance == .dark ? Color.white.opacity(0.07) : .white)
        return content()
            .padding(.horizontal, 16)
            .padding(.vertical, onPreview ? 12 : 16)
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
            .font(CareTypography.headline)
            .frame(minWidth: 48, maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 12)
            .foregroundStyle(primary ? (appearance == .dark ? pine : .white) : .primary)
            .background(primary ? (appearance == .dark ? leaf : pine) : .primary.opacity(0.06), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}


private struct ReplyRowObservation: ViewModifier {
    let revision: UInt64
    let isPending: Bool
    let hasReply: Bool
    let onVisible: () -> Void
    @State private var isVisible = false

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollVisibilityChange(threshold: 0.1) { visible in
                    isVisible = visible
                    if visible { onVisible() }
                }
                .onChange(of: revision) { _, _ in if isVisible { onVisible() } }
                .onChange(of: isPending) { _, _ in if isVisible { onVisible() } }
                .onChange(of: hasReply) { _, _ in if isVisible { onVisible() } }
        } else {
            content.onAppear(perform: onVisible)
                .onChange(of: isPending) { _, _ in onVisible() }
                .onChange(of: revision) { _, _ in onVisible() }
        }
    }
}
