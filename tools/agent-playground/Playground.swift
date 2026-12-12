import Foundation

private enum PlaygroundError: LocalizedError {
    case invalidInput, invalidEndpoint, badCandidate, storage, nothingToUndo

    var errorDescription: String? {
        switch self {
        case .invalidInput: "Enter a synthetic message and select a provider."
        case .invalidEndpoint: "Use a local HTTP endpoint such as http://127.0.0.1:8080/reply."
        case .badCandidate: "Candidate must return a typed Pip reply within 30 seconds."
        case .storage: "The temporary care store is unavailable."
        case .nothingToUndo: "There is no saved action to undo."
        }
    }
}

private final class LocalCandidate: NSObject, URLSessionTaskDelegate, PipReplyProvider {
    private struct Input: Encodable {
        let request: PipRequest
        let catalog: PipCapabilityCatalog
    }

    private let endpoint: URL

    init(_ value: String) throws {
        guard let parts = URLComponents(string: value),
              ["http", "https"].contains(parts.scheme ?? ""),
              ["localhost", "127.0.0.1"].contains(parts.host ?? ""),
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              let url = parts.url else { throw PlaygroundError.invalidEndpoint }
        endpoint = url
    }

    func reply(to request: PipRequest) async throws -> PipReply {
        guard let catalog = PipCapabilityCatalog.bundled else { throw PlaygroundError.badCandidate }
        var call = URLRequest(url: endpoint, timeoutInterval: 30)
        call.httpMethod = "POST"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.httpBody = try JSONEncoder().encode(Input(request: request, catalog: catalog))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: call)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw PlaygroundError.badCandidate }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 65_536 else { throw PlaygroundError.badCandidate }
                data.append(byte)
            }
            return try JSONDecoder().decode(PipReply.self, from: data)
        } catch {
            throw PlaygroundError.badCandidate
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@main
@MainActor
struct Playground {
    struct Command: Decodable {
        enum Action: String, Decodable { case state, send, undo, reset }
        enum Provider: String, Decodable { case bundled, candidate }

        let action: Action
        let text: String?
        let provider: Provider?
        let endpoint: String?
        let composerSelections: [String]?
    }

    struct Turn: Encodable {
        let request: PipRequest
        var reply: PipReply?
        var action: String?
        var error: String?
        var milliseconds: Int?
    }

    struct State: Encodable {
        let chat: [ChatLine]
        let care: [CareEntry]
        let canUndo: Bool
        let turn: Turn?
    }

    struct Result: Encodable {
        let state: State?
        let error: String?
    }

    static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw PlaygroundError.storage }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        var store = CareStore(storageDirectory: directory.appending(path: UUID().uuidString))
        let bundled = LocalPipModel()
        var turn: Turn?
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        while let input = readLine() {
            let result: Result
            do {
                let command = try JSONDecoder().decode(Command.self, from: Data(input.utf8))
                switch command.action {
                case .state:
                    break
                case .reset:
                    store = CareStore(storageDirectory: directory.appending(path: UUID().uuidString))
                    turn = nil
                case .undo:
                    let chat = try store.recentChat(limit: 100)
                    guard let receipt = chat.last(where: { store.canUndo(receipt: $0.id) }) else {
                        throw PlaygroundError.nothingToUndo
                    }
                    try store.undo(receipt: receipt.id)
                case .send:
                    turn = try await send(command, store: store, bundled: bundled)
                }
                guard !store.unavailable else { throw PlaygroundError.storage }
                let chat = try store.recentChat(limit: 100)
                result = Result(state: State(chat: chat, care: Array(store.entries.prefix(100)),
                                              canUndo: chat.contains { store.canUndo(receipt: $0.id) }, turn: turn), error: nil)
            } catch {
                result = Result(state: nil, error: (error as? PlaygroundError)?.errorDescription ?? PlaygroundError.storage.errorDescription)
            }
            let data = try encoder.encode(result)
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([10]))
        }
    }

    private static func send(_ command: Command, store: CareStore, bundled: LocalPipModel) async throws -> Turn {
        guard let text = command.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let selection = command.provider else { throw PlaygroundError.invalidInput }
        let provider: any PipReplyProvider
        switch selection {
        case .bundled: provider = bundled
        case .candidate: provider = try LocalCandidate(command.endpoint ?? "")
        }

        let started = ContinuousClock.now
        let prior = try store.recentChat(limit: PipConversation.contextLimit)
        let line = ChatLine(caregiver: true, text: text)
        let placeholder = ChatLine(caregiver: false, text: "")
        try store.beginMessage(line, reply: placeholder)
        let request = PipConversation.request(for: text, prior: prior, lastEntryKind: store.lastChatEntry?.kind,
                                              composerSelections: command.composerSelections ?? [])
        var turn = Turn(request: request)
        do {
            if let message = PipConversation.localTrackingResponse(to: text, store: store, now: line.date) {
                turn.action = "localTrackingReply"
                try store.updateReply(placeholder.id, text: message, agentAction: "localTrackingReply", verifiedTrackingReply: true)
            } else {
                let reply = try await provider.reply(to: request)
                turn.reply = reply
                turn.action = reply.actionName
                try PipConversation.finish(reply, in: store, line: line, replyID: placeholder.id)
            }
        } catch {
            turn.error = (error as? PlaygroundError)?.errorDescription
                ?? (error is PipConversation.Failure ? "App rejected the proposed care write." : "The turn could not complete.")
            try PipConversation.fail(in: store, replyID: placeholder.id)
        }
        let elapsed = started.duration(to: .now).components
        turn.milliseconds = Int(elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000)
        return turn
    }
}
