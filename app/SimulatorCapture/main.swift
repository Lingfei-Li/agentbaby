import AppKit
import AVFoundation
import CoreImage
import Network
import Vision

// All connection and voice state runs on the main queue. Video conversion and
// classification run on the capture queue, with one JPEG in flight at a time.
final class Video: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "agentbaby.simulator.video")
    let capture = AVCaptureSession()
    let context = CIContext()
    let connection: NWConnection
    var lastFrame = -Double.infinity
    var lastDetection = -Double.infinity
    var sending = false

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        queue.async {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.capture.canAddInput(input) else { self.sendStatus("unavailable"); return }
            self.capture.sessionPreset = .medium
            self.capture.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.queue)
            guard self.capture.canAddOutput(output) else { self.sendStatus("unavailable"); return }
            self.capture.addOutput(output)
            self.capture.startRunning()
            if !self.capture.isRunning { self.sendStatus("unavailable") }
        }
    }

    func stop() { queue.async { self.capture.stopRunning() } }

    func sendStatus(_ value: String) { send(Data(value.utf8), .text, connection) }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !sending, now - lastFrame >= 0.1, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        lastFrame = now
        if now - lastDetection >= 1 {
            lastDetection = now
            let request = VNClassifyImageRequest()
            try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
            let item = request.results?.first { $0.confidence >= 0.55 && ($0.identifier.contains("bottle") || $0.identifier.contains("diaper")) }
            sendStatus(item.map { $0.identifier.contains("bottle") ? "bottle" : "diaper" } ?? "none")
        }
        guard let jpeg = context.jpegRepresentation(of: CIImage(cvPixelBuffer: buffer), colorSpace: CGColorSpaceCreateDeviceRGB()) else { return }
        sending = true
        send(jpeg, .binary, self.connection) { self.queue.async { self.sending = false } }
    }
}

func send(_ data: Data, _ opcode: NWProtocolWebSocket.Opcode, _ connection: NWConnection, done: @escaping () -> Void = {}) {
    let context = NWConnection.ContentContext(identifier: "capture", metadata: [NWProtocolWebSocket.Metadata(opcode: opcode)])
    connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { _ in done() })
}

@MainActor
final class Client {
    let connection: NWConnection
    let voice = Microphone()
    var video: Video?
    var closed = false

    init(_ connection: NWConnection) { self.connection = connection }

    func close() {
        guard !closed else { return }
        closed = true
        voice.stop()
        video?.stop()
        connection.cancel()
    }

    private var authenticated = false

    func listen(token: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if let self, !self.authenticated { self.close() }
        }
        connection.start(queue: .main)
        connection.receiveMessage { data, _, _, _ in
            MainActor.assumeIsolated { self.accept(data, token: token) }
        }
    }

    private func accept(_ data: Data?, token: String) {
        guard let data, let command = String(data: data, encoding: .utf8) else { close(); return }
        let parts = command.split(separator: " ")
        guard parts.first == Substring(token) else { close(); return }
        authenticated = true
        let held = parts.count == 3 && parts[1] == "hold"
        if parts.count == 2, parts[1] == "camera" { camera() }
        else if parts.count == 3, parts[1] == "voice" || held {
            microphone(locale: Locale(identifier: String(parts[2])), held: held)
        } else { close(); return }
        connection.receiveMessage { data, _, _, _ in
            MainActor.assumeIsolated {
                guard held, data == Data("finish".utf8) else { self.close(); return }
                self.voice.finishUtterance()
                self.connection.receiveMessage { _, _, _, _ in MainActor.assumeIsolated { self.close() } }
            }
        }
    }

    func camera() {
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard !closed else { return }
            guard allowed else { send(Data("denied".utf8), .text, connection); return }
            video = Video(connection)
            video?.start()
        }
    }

    func microphone(locale: Locale, held: Bool) {
        voice.start(locale: locale, held: held) { [weak self] update in
            guard let self, !closed, let bytes = try? JSONEncoder().encode(update) else { return }
            send(bytes, .binary, connection)
        }
    }
}

umask(0o077)
let cache = URL(fileURLWithPath: CommandLine.arguments[1])
let marker = URL(fileURLWithPath: CommandLine.arguments[2])
let token = UUID().uuidString + UUID().uuidString
let parameters = NWParameters.tcp
parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
let webSocket = NWProtocolWebSocket.Options()
webSocket.autoReplyPing = true
parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
let listener = try NWListener(using: parameters)
listener.stateUpdateHandler = { state in
    switch state {
    case .ready:
        do {
            let config: [String: Any] = ["port": Int(listener.port!.rawValue), "token": token]
            try JSONSerialization.data(withJSONObject: config).write(to: cache, options: .atomic)
            try Data(token.utf8).write(to: marker, options: .atomic)
            // Xcode moves data containers during installation. Use a stable host
            // marker to retire this helper when another one takes its place.
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                guard (try? String(contentsOf: marker, encoding: .utf8)) == token else { NSApp.terminate(nil); return }
            }
        } catch { NSApp.terminate(nil) }
    case .failed: NSApp.terminate(nil)
    default: break
    }
}
listener.newConnectionHandler = { connection in
    MainActor.assumeIsolated { Client(connection).listen(token: token) }
}
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
listener.start(queue: .main)
application.run()
