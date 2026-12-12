import AVFoundation
import Speech

/// Uses the Mac's local transcription model independently of system Dictation.
@MainActor
final class Microphone {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var work: Task<Void, Never>?
    private var results: Task<Void, Never>?
    private var tapped = false
    private var finishing = false
    private var transcript = ""
    private var lastUpdate = -Double.infinity

    func start(locale requestedLocale: Locale, held: Bool, update: @escaping (SimulatorVoiceUpdate) -> Void) {
        work = Task { [self] in
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    if !Task.isCancelled { fail(update, reason: .permission) }
                    return
                }
                guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale) else {
                    if !Task.isCancelled { fail(update, reason: .language) }
                    return
                }
                try Task.checkCancellation()
                let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
                if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try await install.downloadAndInstall()
                }
                try Task.checkCancellation()
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw CocoaError(.featureUnsupported)
                }
                try Task.checkCancellation()
                let node = engine.inputNode
                let source = node.outputFormat(forBus: 0)
                guard source.sampleRate > 0, source.channelCount > 0,
                      let converter = AVAudioConverter(from: source, to: format) else { fail(update, reason: .input); return }
                let analyzer = SpeechAnalyzer(modules: [module])
                self.analyzer = analyzer
                let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .bufferingNewest(32))
                self.input = input
                try await analyzer.start(inputSequence: stream)
                try Task.checkCancellation()
                results = Task {
                    var finalized: [String] = []
                    do {
                        for try await result in module.results {
                            guard !Task.isCancelled else { return }
                            let words = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                            if held {
                                if result.isFinal, !words.isEmpty { finalized.append(words) }
                                let partial = !result.isFinal && !words.isEmpty ? [words] : []
                                transcript = (finalized + partial).joined(separator: " ")
                                if !finishing {
                                    update(.init(recording: true, transcript: transcript, level: 0, final: false, failed: false))
                                }
                            } else {
                                transcript = words
                                update(.init(recording: !result.isFinal, transcript: transcript, level: 0, final: result.isFinal, failed: false))
                                if result.isFinal { stop(); return }
                            }
                        }
                        if held && !Task.isCancelled {
                            if finishing {
                                update(.init(recording: false, transcript: finalized.joined(separator: " "), level: 0, final: true, failed: false))
                                stop()
                            } else {
                                fail(update)
                            }
                        }
                    } catch { if !Task.isCancelled { fail(update) } }
                }
                node.installTap(onBus: 0, bufferSize: 2048, format: source) { [weak self] buffer, _ in
                    // The engine owns the input buffer. Convert into independent storage before yielding.
                    let count = ceil(Double(buffer.frameLength) * format.sampleRate / source.sampleRate) + 16
                    guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return }
                    var supplied = false
                    var error: NSError?
                    let status = converter.convert(to: converted, error: &error) { _, state in
                        if supplied { state.pointee = .noDataNow; return nil }
                        supplied = true
                        state.pointee = .haveData
                        return buffer
                    }
                    guard status != .error, converted.frameLength > 0 else { return }
                    input.yield(AnalyzerInput(buffer: converted))
                    guard let samples = buffer.floatChannelData?[0] else { return }
                    let peak = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)).reduce(Float.zero) { max($0, abs($1)) }
                    Task { @MainActor in
                        guard let self, self.tapped else { return }
                        let now = ProcessInfo.processInfo.systemUptime
                        if now - self.lastUpdate >= 0.09 {
                            self.lastUpdate = now
                            update(.init(recording: true, transcript: self.transcript, level: min(1, Double(peak) * 4), final: false, failed: false))
                        }
                    }
                }
                tapped = true
                engine.prepare()
                try engine.start()
                update(.init(recording: true, transcript: "", level: 0, final: false, failed: false))
            } catch {
                if !Task.isCancelled { fail(update) }
            }
        }
    }

    private func fail(_ update: (SimulatorVoiceUpdate) -> Void, reason: SimulatorVoiceUpdate.Failure = .transcription) {
        update(.init(recording: false, transcript: transcript, level: 0, final: false, failed: true, failure: reason))
        stop()
    }

    func finishUtterance() {
        guard tapped, let analyzer else { return }
        finishing = true
        stopInput()
        work = Task {
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            catch {
                if !Task.isCancelled { await analyzer.cancelAndFinishNow() }
            }
        }
    }

    func stop() {
        work?.cancel()
        results?.cancel()
        stopInput()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    private func stopInput() {
        if tapped {
            tapped = false
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        input?.finish()
        input = nil
    }
}
