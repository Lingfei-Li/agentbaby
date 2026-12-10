import AVFoundation
import Observation
import Speech

@MainActor @Observable
final class VoiceCapture {
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var sessionID: UUID?
    private(set) var level = 0.0
    var starting: Bool { sessionID != nil && !recording }
    private(set) var completedTurn = 0
    private(set) var recording = false
    private(set) var transcript = ""
    var message: LocalizedStringResource?

    func start() {
        guard sessionID == nil else { return }
        message = nil
        transcript = ""
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        let id = UUID()
        sessionID = id
        Task {
            let recognizer = SFSpeechRecognizer(locale: .current)
            guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                finish(id, message: "On-device speech is unavailable. You can type your care note.")
                return
            }
            let speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard sessionID == id else { return }
            guard speech == .authorized, await AVAudioApplication.requestRecordPermission() else {
                finish(id, message: "Speech or microphone access is off. You can type your care note.")
                return
            }
            guard sessionID == id else { return }
            do {
                try begin(using: recognizer, id: id)
            } catch {
                finish(id, message: "The microphone couldn’t start. You can type your care note.")
            }
        }
    }

    func stop() {
        guard sessionID != nil else { return }
        sessionID = nil
        if request != nil {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            request?.endAudio()
            task?.cancel()
            try? AVAudioSession.sharedInstance().setActive(false)
        }
        task = nil
        request = nil
        recording = false
    }

    private func finish(_ id: UUID, message: LocalizedStringResource? = nil) {
        guard sessionID == id else { return }
        stop()
        self.message = message
    }

    private func begin(using recognizer: SFSpeechRecognizer, id: UUID) throws {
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
        try engine.start()
        recording = true
        task = recognizer.recognitionTask(with: bufferRequest) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.sessionID == id else { return }
                if let text { self.transcript = text }
                if final || failed {
                    if final && !failed { self.completedTurn += 1 }
                    self.finish(id, message: failed ? "Speech stopped. You can edit your care note." : nil)
                }
            }
        }
    }
}
