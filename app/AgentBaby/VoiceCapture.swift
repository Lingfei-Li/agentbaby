import AVFoundation
import Observation
import Speech

@MainActor @Observable
final class VoiceCapture {
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var sessionID: UUID?
    private var finalTranscript: String?
    private var utteranceCompletion: ((String?) -> Void)?
    private var finalizationTimeout: Task<Void, Never>?
    @ObservationIgnored private var health: HealthDiagnostics.Span?
    @ObservationIgnored private var firstResult = false
    private(set) var level = 0.0
    var starting: Bool { sessionID != nil && !recording }
    private(set) var completedTurn = 0
    private(set) var recording = false
    private(set) var transcript = ""
    private(set) var retryableFailure = false
    var message: LocalizedStringResource?

    #if DEBUG && targetEnvironment(simulator)
    private var bridge: SimulatorCaptureClient?
    #endif

    func start(holdToTalk: Bool = false) {
        guard sessionID == nil else { return }
        message = nil
        retryableFailure = false
        transcript = ""
        finalTranscript = nil
        let span = HealthDiagnostics.begin(.voice)
        span.record(.start, .started)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            if holdToTalk, ProcessInfo.processInfo.arguments.contains("-testHeldComposerSpeech") {
                sessionID = UUID()
                recording = true
                transcript = "Draft speech"
            } else if holdToTalk, ProcessInfo.processInfo.arguments.contains("-testHeldComposerSilence") {
                sessionID = UUID()
                recording = true
            } else if holdToTalk, ProcessInfo.processInfo.arguments.contains("-testHeldComposerInterrupt") {
                let id = UUID()
                sessionID = id
                recording = true
                recognitionFailed(id)
            } else if holdToTalk {
                message = "On-device speech is unavailable. You can type your care note."
            } else if ProcessInfo.processInfo.arguments.contains("-testLiveMicrophone") {
                sessionID = UUID()
                recording = true
            }
            span.record(.ready, recording ? .success : .unavailable)
            return
        }
        #endif
        health = span
        firstResult = false
        let id = UUID()
        sessionID = id
        #if DEBUG && targetEnvironment(simulator)
        let channel = holdToTalk ? "hold" : "voice"
        bridge = SimulatorCaptureClient(channel: channel + " " + Locale.current.identifier, observing: span, receive: { [weak self] packet in
            guard let self, self.sessionID == id, case .data(let bytes) = packet else { return }
            guard let update = try? JSONDecoder().decode(SimulatorVoiceUpdate.self, from: bytes) else {
                span.record(.recognition, .failed, failure: .init(kind: .decode))
                return
            }
            if self.utteranceCompletion == nil {
                if update.recording && !self.recording { span.record(.ready) }
                self.recording = update.recording
                self.level = update.level
            }
            self.transcript = update.transcript
            self.recordFirstResult(update.transcript, observing: span)
            if update.final && !update.failed {
                self.finalTranscript = update.transcript
                self.completedTurn += 1
            }
            if !update.recording {
                let reason: LocalizedStringResource = switch update.failure {
                case .permission: "Allow SimulatorCapture in Mac Settings → Privacy & Security → Microphone."
                case .language: "Local speech recognition on this Mac doesn’t support the selected language."
                case .input: "Choose an available microphone in Mac Settings → Sound → Input."
                default: "Local transcription stopped. Try again or type your care note."
                }
                if update.failed {
                    switch update.failure {
                    case .permission: span.record(.audioPermission, .denied)
                    case .language: span.record(.ready, .unavailable, failure: .init(kind: .unsupported))
                    case .input: span.record(.ready, .failed, failure: .init(kind: .audio))
                    default: span.record(.recognition, .failed, failure: .init(kind: .speech))
                    }
                }
                self.finish(id, message: update.failed ? reason : nil, retryable: holdToTalk, outcome: update.failed ? .failed : .success)
            }
        }, ended: { [weak self] in
            self?.finish(id, message: "Simulator capture disconnected. Restart the Mac bridge.", retryable: holdToTalk, outcome: .failed)
        })
        if bridge != nil { return }
        if holdToTalk {
            finish(id, message: "Start SimulatorCapture on your Mac to use Hold to talk.", retryable: true, outcome: .unavailable)
            return
        }
        #endif
        Task {
            let recognizer = SFSpeechRecognizer(locale: .current)
            guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                span.record(.ready, .unavailable, failure: .init(kind: .speech))
                finish(id, message: "On-device speech is unavailable. You can type your care note.", outcome: .unavailable)
                return
            }
            let speechStart = ContinuousClock.now
            let speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard sessionID == id else { return }
            span.record(.permission, speech == .authorized ? .success : .denied, since: speechStart)
            let audioStart = ContinuousClock.now
            let allowed = speech == .authorized ? await AVAudioApplication.requestRecordPermission() : false
            guard sessionID == id else { return }
            if speech == .authorized {
                span.record(.audioPermission, allowed ? .success : .denied, since: audioStart)
            }
            guard allowed else {
                finish(id, message: "Speech or microphone access is off. You can type your care note.", outcome: .denied)
                return
            }
            do {
                try begin(using: recognizer, id: id, holdToTalk: holdToTalk, observing: span)
            } catch {
                let value = error as NSError
                let code = [AVFoundationErrorDomain, NSOSStatusErrorDomain].contains(value.domain) ? value.code : nil
                span.record(.ready, .failed, failure: .init(kind: .audio, code: code))
                finish(id, message: "The microphone couldn’t start. You can type your care note.", outcome: .failed)
            }
        }
    }

    func finishUtterance(_ completion: @escaping (String?) -> Void) {
        guard let id = sessionID, recording else {
            stop()
            completion(finalTranscript)
            return
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting"), request == nil {
            let result = transcript.isEmpty ? nil : "Spoken test message"
            stop()
            completion(result)
            return
        }
        #endif
        utteranceCompletion = completion
        stopInput()
        #if DEBUG && targetEnvironment(simulator)
        bridge?.finishUtterance()
        #endif
        request?.endAudio()
        finalizationTimeout = Task {
            do { try await Task.sleep(for: .milliseconds(1200)) }
            catch { return }
            let error: LocalizedStringResource? = transcript.isEmpty ? nil : "Speech stopped. You can edit your care note."
            finish(id, message: error)
        }
    }

    func stop(interrupted: Bool = false) {
        if interrupted { health?.record(.interruption) }
        stop(outcome: .cancelled)
    }

    func observeInterruption(_ kind: AVAudioSession.InterruptionType) {
        health?.record(kind == .began ? .interruption : .resumed)
    }

    private func stop(outcome: HealthDiagnostics.Outcome) {
        guard sessionID != nil else { return }
        health?.record(.stop, outcome)
        health = nil
        sessionID = nil
        finalizationTimeout?.cancel()
        finalizationTimeout = nil
        utteranceCompletion = nil
        #if DEBUG && targetEnvironment(simulator)
        bridge?.stop()
        bridge = nil
        #endif
        stopInput()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }

    private func stopInput() {
        if request != nil, recording {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            try? AVAudioSession.sharedInstance().setActive(false)
        }
        recording = false
    }

    private func recognitionFailed(_ id: UUID) {
        if transcript.isEmpty {
            let message: LocalizedStringResource? = utteranceCompletion == nil
                ? "No speech was captured. Hold to try again, or type your care note."
                : nil
            finish(id, message: message, retryable: true, outcome: .failed)
        } else {
            finish(id, message: "Speech stopped. You can edit your care note.", outcome: .failed)
        }
    }

    private func finish(_ id: UUID, message: LocalizedStringResource? = nil, retryable: Bool = false,
                        outcome: HealthDiagnostics.Outcome = .success) {
        guard sessionID == id else { return }
        let completion = utteranceCompletion
        stop(outcome: outcome)
        retryableFailure = retryable
        self.message = message
        completion?(finalTranscript)
    }

    private func recordFirstResult(_ text: String, observing span: HealthDiagnostics.Span) {
        guard !firstResult, !text.isEmpty else { return }
        firstResult = true
        span.record(.firstResult)
    }

    private func begin(using recognizer: SFSpeechRecognizer, id: UUID, holdToTalk: Bool, observing span: HealthDiagnostics.Span) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        let bufferRequest = SFSpeechAudioBufferRecognitionRequest()
        bufferRequest.requiresOnDeviceRecognition = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? audio.setActive(false)
            throw CocoaError(.featureUnsupported)
        }
        request = bufferRequest
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            bufferRequest.append(buffer)
            if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                let peak = (0..<Int(buffer.frameLength)).reduce(Float.zero) { max($0, abs(samples[$1])) }
                Task { @MainActor [weak self] in
                    guard let self, self.sessionID == id else { return }
                    self.level = min(1, Double(peak) * 4)
                }
            }
        }
        engine.prepare()
        recording = true
        try engine.start()
        span.record(.ready)
        task = recognizer.recognitionTask(with: bufferRequest) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.sessionID == id else { return }
                if let text {
                    self.transcript = text
                    self.recordFirstResult(text, observing: span)
                }
                if final || failed {
                    if failed { span.record(.recognition, .failed, failure: .init(kind: .speech)) }
                    if final && !failed {
                        self.finalTranscript = self.transcript
                        self.completedTurn += 1
                    }
                    if failed && holdToTalk { self.recognitionFailed(id) }
                    else {
                        self.finish(id, message: failed ? "Speech stopped. You can edit your care note." : nil,
                                    outcome: failed ? .failed : .success)
                    }
                }
            }
        }
    }
}
