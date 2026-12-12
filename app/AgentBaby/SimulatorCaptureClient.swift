#if DEBUG && targetEnvironment(simulator)
import Foundation

/// The launcher writes a per-run credential into this simulator app's cache.
@MainActor
final class SimulatorCaptureClient {
    struct Endpoint: Codable {
        let port: UInt16
        let token: String
    }
    private let socket: URLSessionWebSocketTask
    private let session: URLSession
    private var reader: Task<Void, Never>?

    init?(channel: String, observing span: HealthDiagnostics.Span,
          receive: @escaping (URLSessionWebSocketTask.Message) -> Void, ended: @escaping () -> Void) {
        let file = URL.cachesDirectory.appending(path: "simulator-capture.json")
        let endpoint: Endpoint
        do {
            endpoint = try JSONDecoder().decode(Endpoint.self, from: Data(contentsOf: file))
        } catch {
            span.record(.connect, .unavailable, failure: .classify(error))
            return nil
        }
        guard let url = URL(string: "ws://127.0.0.1:\(endpoint.port)/") else {
            span.record(.connect, .failed, failure: .init(kind: .configuration))
            return nil
        }
        session = URLSession(configuration: .ephemeral)
        socket = session.webSocketTask(with: url)
        socket.resume()
        span.record(.connect, .started)
        reader = Task { [socket] in
            do {
                try await socket.send(.string(endpoint.token + " " + channel))
                var firstPacket = true
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    guard !Task.isCancelled else { return }
                    if firstPacket {
                        firstPacket = false
                        span.record(.connect)
                    }
                    receive(message)
                }
            } catch {
                guard !Task.isCancelled else { return }
                let classification = HealthDiagnostics.Failure.classify(error)
                let cancelled = classification.kind == .cancellation
                span.record(.connect, cancelled ? .cancelled : .failed,
                            failure: .init(kind: cancelled ? .cancellation : .transport, code: classification.code))
                ended()
            }
        }
    }

    func finishUtterance() {
        Task { [socket] in try? await socket.send(.string("finish")) }
    }

    func stop() {
        reader?.cancel()
        socket.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}
#endif
