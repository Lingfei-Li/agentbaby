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
    var session: AVCaptureSession { pipeline.session }

    #if DEBUG && targetEnvironment(simulator)
    private var bridge: SimulatorCaptureClient?
    private(set) var simulatorFrame: UIImage?
    #endif

    func setVisible(_ visible: Bool) async {
        let id = UUID()
        activation = id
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
        #if DEBUG
        if ProcessInfo.processInfo.environment["SIMULATE_UNAVAILABLE_CAMERA"] == "1" || ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            status = ProcessInfo.processInfo.arguments.contains("-testLiveCamera") ? .live : .unavailable
            return
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        status = .starting
        bridge = SimulatorCaptureClient(channel: "camera", receive: { [weak self] packet in
            guard let self, self.activation == id else { return }
            switch packet {
            case .data(let bytes):
                if let image = UIImage(data: bytes) {
                    self.simulatorFrame = image
                    self.status = .live
                }
            case .string(let value):
                if value == "denied" { self.status = .denied }
                else if value == "unavailable" { self.status = .unavailable }
                else { self.suggestion = CareKind(rawValue: value) }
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
            return
        }
        status = .starting
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard activation == id, !Task.isCancelled else { return }
        guard allowed else {
            status = .denied
            return
        }
        pipeline.start { [weak self] running in
            Task { @MainActor in
                guard let self, self.activation == id else { return }
                self.status = running ? .live : .unavailable
            }
        } onDetection: { [weak self] kind in
            Task { @MainActor in
                guard let self, self.activation == id, self.status == .live else { return }
                self.suggestion = kind
            }
        }
    }
}

private final class CameraPipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "agentbaby.camera", qos: .userInitiated)
    private var configured = false
    private var onDetection: (@Sendable (CareKind?) -> Void)?
    private var lastFrame = -Double.infinity

    func start(onStatus: @escaping @Sendable (Bool) -> Void, onDetection: @escaping @Sendable (CareKind?) -> Void) {
        queue.async {
            guard self.configure() else {
                onStatus(false)
                return
            }
            self.onDetection = onDetection
            self.lastFrame = -.infinity
            self.session.startRunning()
            onStatus(self.session.isRunning)
        }
    }

    func stop() {
        queue.async {
            self.onDetection = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() -> Bool {
        if configured { return true }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        let output = AVCaptureVideoDataOutput()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .medium
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            return false
        }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        configured = true
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = ProcessInfo.processInfo.systemUptime
        guard let onDetection, time - lastFrame >= 1,
              let frame = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = time

        let request = VNClassifyImageRequest()
        try? VNImageRequestHandler(cvPixelBuffer: frame, orientation: .right).perform([request])
        let candidate = request.results?.first {
            $0.confidence >= 0.55 && ($0.identifier.contains("bottle") || $0.identifier.contains("diaper"))
        }
        onDetection(candidate.map { $0.identifier.contains("diaper") ? .diaper : .bottle })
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
