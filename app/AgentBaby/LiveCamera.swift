import AVFoundation
import Observation
import SwiftUI
import Vision

@MainActor @Observable
final class LiveCamera {
    enum Status { case idle, unavailable, denied, starting, live }

    private(set) var status = Status.idle
    private(set) var suggestion: CareKind?
    private let pipeline = CameraPipeline()
    private var activation = UUID()
    @ObservationIgnored private var health: HealthDiagnostics.Span?
    @ObservationIgnored private var firstResult = false
    var session: AVCaptureSession { pipeline.session }

    #if DEBUG && targetEnvironment(simulator)
    private var bridge: SimulatorCaptureClient?
    private(set) var simulatorFrame: UIImage?
    #endif

    func setVisible(_ visible: Bool) async {
        health?.record(.stop, status == .starting ? .cancelled : .success)
        health = nil
        let id = UUID()
        activation = id
        firstResult = false
        suggestion = nil
        #if DEBUG && targetEnvironment(simulator)
        bridge?.stop()
        bridge = nil
        simulatorFrame = nil
        #endif
        guard visible else {
            if status == .starting || status == .live { status = .idle }
            pipeline.stop()
            return
        }
        let span = HealthDiagnostics.begin(.camera)
        health = span
        span.record(.start, .started)
        #if DEBUG
        if ProcessInfo.processInfo.environment["SIMULATE_UNAVAILABLE_CAMERA"] == "1" || ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            status = ProcessInfo.processInfo.arguments.contains("-testLiveCamera") ? .live : .unavailable
            span.record(.ready, status == .live ? .success : .unavailable)
            return
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        status = .starting
        bridge = SimulatorCaptureClient(channel: "camera", observing: span, receive: { [weak self] packet in
            guard let self, self.activation == id else { return }
            switch packet {
            case .data(let bytes):
                if let image = UIImage(data: bytes) {
                    self.simulatorFrame = image
                    if self.status != .live { span.record(.ready) }
                    self.status = .live
                    self.recordFirstResult(span)
                }
            case .string(let value):
                if value == "denied" {
                    span.record(.permission, .denied)
                    self.status = .denied
                } else if value == "unavailable" {
                    span.record(.ready, .unavailable, failure: .init(kind: .camera))
                    self.status = .unavailable
                } else {
                    self.suggestion = CareKind(rawValue: value)
                }
            @unknown default: break
            }
        }, ended: { [weak self] in
            guard let self, self.activation == id else { return }
            self.simulatorFrame = nil
            if self.status != .denied { self.status = .unavailable }
        })
        if bridge != nil { return }
        #endif
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
            status = .unavailable
            span.record(.ready, .unavailable, failure: .init(kind: .camera))
            return
        }
        status = .starting
        let permissionStart = ContinuousClock.now
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard activation == id, !Task.isCancelled else {
            if activation == id { span.record(.permission, .cancelled, since: permissionStart) }
            return
        }
        span.record(.permission, allowed ? .success : .denied, since: permissionStart)
        guard allowed else {
            status = .denied
            return
        }
        pipeline.start(observing: span) { [weak self] running in
            Task { @MainActor in
                guard let self, self.activation == id else { return }
                self.status = running ? .live : .unavailable
            }
        } onDetection: { [weak self] kind, succeeded in
            Task { @MainActor in
                guard let self, self.activation == id, self.status == .live else { return }
                self.suggestion = kind
                if succeeded { self.recordFirstResult(span) }
            }
        }
    }

    private func recordFirstResult(_ span: HealthDiagnostics.Span) {
        guard !firstResult else { return }
        firstResult = true
        span.record(.firstResult)
    }
}

private final class CameraPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "agentbaby.camera", qos: .userInitiated)
    private var configured = false
    private var onDetection: (@Sendable (CareKind?, Bool) -> Void)?
    private var lastFrame = -Double.infinity
    private var health: HealthDiagnostics.Span?
    private var reportedVisionFailure = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        let center = NotificationCenter.default
        for (name, stage): (Notification.Name, HealthDiagnostics.Stage) in [
            (AVCaptureSession.wasInterruptedNotification, .interruption),
            (AVCaptureSession.interruptionEndedNotification, .resumed),
            (AVCaptureSession.runtimeErrorNotification, .ready)
        ] {
            observers.append(center.addObserver(forName: name, object: session, queue: nil) { [weak self] notification in
                let code = (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)
                    .flatMap { $0.domain == AVFoundationErrorDomain ? $0.code : nil }
                self?.queue.async { [weak self] in
                    if stage == .ready {
                        self?.health?.record(stage, .failed, failure: .init(kind: .camera, code: code))
                    } else {
                        self?.health?.record(stage)
                    }
                }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func start(observing span: HealthDiagnostics.Span, onStatus: @escaping @Sendable (Bool) -> Void, onDetection: @escaping @Sendable (CareKind?, Bool) -> Void) {
        queue.async {
            self.health = span
            self.reportedVisionFailure = false
            do {
                try self.configure()
            } catch {
                let failure: HealthDiagnostics.Failure
                if let setup = error as? SetupFailure {
                    failure = .init(kind: setup == .missingDevice ? .unavailable : .configuration)
                } else {
                    let error = error as NSError
                    failure = .init(kind: .camera, code: error.domain == AVFoundationErrorDomain ? error.code : nil)
                }
                span.record(.ready, .failed, failure: failure)
                onStatus(false)
                return
            }
            self.onDetection = onDetection
            self.lastFrame = -.infinity
            self.session.startRunning()
            let running = self.session.isRunning
            span.record(.ready, running ? .success : .failed, failure: running ? nil : .init(kind: .camera))
            onStatus(running)
        }
    }

    func stop() {
        queue.async {
            self.onDetection = nil
            self.health = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private enum SetupFailure: Error { case missingDevice, rejectedInput, rejectedOutput }

    private func configure() throws {
        if configured { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else { throw SetupFailure.missingDevice }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .medium
        guard session.canAddInput(input) else { throw SetupFailure.rejectedInput }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            throw SetupFailure.rejectedOutput
        }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = ProcessInfo.processInfo.systemUptime
        guard let onDetection, time - lastFrame >= 1,
              let frame = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = time

        let request = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cvPixelBuffer: frame, orientation: .right).perform([request])
        } catch {
            if !reportedVisionFailure {
                reportedVisionFailure = true
                let error = error as NSError
                health?.record(.recognition, .failed, failure: .init(kind: .vision, code: error.domain == VNErrorDomain ? error.code : nil))
            }
            onDetection(nil, false)
            return
        }
        let candidate = request.results?.first {
            $0.confidence >= 0.55 && ($0.identifier.contains("bottle") || $0.identifier.contains("diaper"))
        }
        onDetection(candidate.map { $0.identifier.contains("diaper") ? .diaper : .bottle }, true)
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        if view.previewLayer.session !== session { view.previewLayer.session = session }
        if let connection = view.previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
