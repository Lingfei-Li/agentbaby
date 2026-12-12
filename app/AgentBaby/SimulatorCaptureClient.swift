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

    init?(channel: String, receive: @escaping (URLSessionWebSocketTask.Message) -> Void, ended: @escaping () -> Void) {
        let file = URL.cachesDirectory.appending(path: "simulator-capture.json")
        guard let data = try? Data(contentsOf: file),
              let endpoint = try? JSONDecoder().decode(Endpoint.self, from: data),
              let url = URL(string: "ws://127.0.0.1:\(endpoint.port)/") else { return nil }
        session = URLSession(configuration: .ephemeral)
        socket = session.webSocketTask(with: url)
        socket.resume()
        reader = Task { [socket] in
            do {
                try await socket.send(.string(endpoint.token + " " + channel))
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    if !Task.isCancelled { receive(message) }
                }
            } catch {
                if !Task.isCancelled { ended() }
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
