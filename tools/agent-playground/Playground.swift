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

enum PlaygroundHTTP {
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func exchange(_ request: URLRequest, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 65_536 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, response)
    }

    static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = start.duration(to: .now).components
        return Int(elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000)
    }
}

final class LocalCandidate {
    struct Input: Encodable, Sendable {
        let request: PipRequest
        let catalog: PipCapabilityCatalog
    }

    struct Inspection: Codable, Sendable {
        let systemPrompt: String?
        let llmRequest: String?
        struct Action: Codable, Sendable {
            let name: String
            let detail: String?
        }

        let toolCalls: [String]?
        let mcps: [String]?
        let actions: [Action]?
        let decisionSummary: String?
    }

    struct Response: Decodable, Sendable {
        let reply: PipReply
        let inspection: Inspection?
    }

    let endpoint: URL

    init(_ value: String) throws {
        guard let parts = URLComponents(string: value),
              ["http", "https"].contains(parts.scheme ?? ""),
              ["localhost", "127.0.0.1"].contains(parts.host ?? ""),
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              let url = parts.url else { throw PlaygroundError.invalidEndpoint }
        endpoint = url
    }

    func invoke(_ input: Input) async throws -> Response {
        var call = URLRequest(url: endpoint, timeoutInterval: 30)
        call.httpMethod = "POST"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.httpBody = try JSONEncoder().encode(input)
        do {
            let (data, response) = try await PlaygroundHTTP.exchange(call, timeout: 30)
            guard response.statusCode == 200 else { throw PlaygroundError.badCandidate }
            let decoder = JSONDecoder()
            if let response = try? decoder.decode(Response.self, from: data) { return response }
            return Response(reply: try decoder.decode(PipReply.self, from: data), inspection: nil)
        } catch {
            throw PlaygroundError.badCandidate
        }
    }
}

@main
@MainActor
struct Playground {
    struct Command: Decodable {
        enum Action: String, Decodable { case state, send, undo, reset }
        enum Provider: String, Codable { case bundled, candidate, devAPI }

        let action: Action
        let text: String?
        let provider: Provider?
        let endpoint: String?
        let composerSelections: [String]?
        let apiModel: String?
        let accessToken: String?
    }

    struct Turn: Encodable {
        enum Outcome: String, Encodable { case applied, localReply, rejected, failed }

        let provider: Command.Provider
        let request: PipRequest?
        var events: [PipPlaygroundEvent] = []
        var gatewayEndpoint: URL?
        var gatewayRequest: DevGateway.Input?
        var gatewayAttempts: [DevGateway.Attempt] = []
        var generations: [PipGenerationTrace] = []
        var incompleteTrace = false
        var candidateEndpoint: URL?
        var candidateRequest: LocalCandidate.Input?
        var candidateInspection: LocalCandidate.Inspection?
        var reply: PipReply?
        var action: String?
        var outcome: Outcome?
        var confirmedChanges: [CareEntry] = []
        var visibleReply: String?
        var error: String?
        var milliseconds: Int?
    }

    struct State: Encodable {
        let chat: [ChatLine]
        let care: [CareEntry]
        let canUndo: Bool
        let nextContext: [PipRequest.Turn]
        let lastEntryKind: CareKind?
        let catalog: PipCapabilityCatalog?
        let devAPI: DevGateway.Catalog?
        let devTokenConfigured: Bool
        let actions: [PipPlaygroundEvent]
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
        var actions: [PipPlaygroundEvent] = []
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
                    actions.removeAll()
                case .undo:
                    let chat = try store.recentChat(limit: 100)
                    guard let receipt = chat.last(where: { store.canUndo(receipt: $0.id) }) else {
                        throw PlaygroundError.nothingToUndo
                    }
                    try store.undo(receipt: receipt.id)
                    actions.append(.init(kind: .app, name: "Undo care entry", status: "Applied", detail: nil))
                case .send:
                    let sent = try await send(command, store: store, bundled: bundled)
                    turn = sent
                    actions.append(contentsOf: sent.events)
                }
                if actions.count > 200 { actions.removeFirst(actions.count - 200) }
                guard !store.unavailable else { throw PlaygroundError.storage }
                let chat = try store.recentChat(limit: 100)
                let nextContext = PipConversation.trackingContext(Array(chat.suffix(PipConversation.contextLimit)))
                result = Result(state: State(chat: chat, care: Array(store.entries.prefix(100)),
                                             canUndo: chat.contains { store.canUndo(receipt: $0.id) },
                                             nextContext: nextContext, lastEntryKind: store.lastChatEntry?.kind,
                                             catalog: PipCapabilityCatalog.bundled, devAPI: DevGateway.Catalog.bundled,
                                             devTokenConfigured: (try? DevGateway.token(nil)) != nil,
                                             actions: actions, turn: turn), error: nil)
            } catch {
                result = Result(state: nil, error: (error as? LocalizedError)?.errorDescription ?? PlaygroundError.storage.errorDescription)
            }
            let data = try encoder.encode(result)
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([10]))
        }
    }

    private static func send(_ command: Command, store: CareStore, bundled: LocalPipModel) async throws -> Turn {
        guard let text = command.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let selection = command.provider else { throw PlaygroundError.invalidInput }
        let candidate = selection == .candidate ? try LocalCandidate(command.endpoint ?? "") : nil
        let gateway = selection == .devAPI ? try gatewayConfig(command) : nil
        let started = ContinuousClock.now
        let prior = try store.recentChat(limit: PipConversation.contextLimit)
        let line = ChatLine(caregiver: true, text: text)
        let placeholder = ChatLine(caregiver: false, text: "")
        try store.beginMessage(line, reply: placeholder)
        let request = PipConversation.request(for: text, prior: prior, lastEntryKind: store.lastChatEntry?.kind,
                                              composerSelections: command.composerSelections ?? [])
        let recorder = PipGenerationRecorder()
        var turn = Turn(provider: selection, request: gateway == nil ? request : nil)
        do {
            if let gateway {
                let input = DevGateway.Input(turnId: UUID().uuidString.lowercased(), input: text, model: gateway.model)
                turn.gatewayEndpoint = gateway.catalog.endpoint
                turn.gatewayRequest = input
                turn.action = "devAPIReply"
                recorder.record(.init(kind: .gateway, name: gateway.model ?? "Server default", status: "Request sent", detail: "Current synthetic draft"))
                let output = try await DevGateway.invoke(input, endpoint: gateway.catalog.endpoint, token: gateway.token) { attempt in
                    turn.gatewayAttempts.append(attempt)
                    let detail = attempt.status == 202 ? "Pending. A replay uses the same request bytes." : attempt.errorCode
                    recorder.record(.init(kind: .gateway, name: "POST /v1/agent/turns",
                                          status: "HTTP \(attempt.status)", detail: detail))
                }
                try store.updateReply(placeholder.id, text: output, agentAction: "devAPIReply")
                turn.outcome = .applied
                recorder.record(.init(kind: .app, name: "Display gateway reply", status: "Applied", detail: "Text response"))
            } else if let message = PipConversation.localTrackingResponse(to: text, store: store, now: line.date) {
                try store.updateReply(placeholder.id, text: message, agentAction: "localTrackingReply", verifiedTrackingReply: true)
                turn.action = "localTrackingReply"
                turn.outcome = .localReply
                recorder.record(.init(kind: .app, name: "Local tracking reply", status: "Answered locally", detail: nil))
            } else {
                let reply: PipReply
                switch selection {
                case .bundled:
                    reply = try await PipGenerationRecorder.$current.withValue(recorder) {
                        try await bundled.reply(to: request)
                    }
                case .candidate:
                    guard let candidate, let catalog = PipCapabilityCatalog.bundled else { throw PlaygroundError.badCandidate }
                    let input = LocalCandidate.Input(request: request, catalog: catalog)
                    turn.candidateEndpoint = candidate.endpoint
                    turn.candidateRequest = input
                    recorder.record(.init(kind: .candidate, name: "Call local candidate", status: "Request sent", detail: nil))
                    let response = try await candidate.invoke(input)
                    turn.candidateInspection = response.inspection
                    for action in response.inspection?.actions ?? [] {
                        recorder.record(.init(kind: .candidate, name: action.name, status: "Reported", detail: action.detail))
                    }
                    for call in response.inspection?.toolCalls ?? [] {
                        recorder.record(.init(kind: .candidate, name: call, status: "Reported tool call", detail: nil))
                    }
                    reply = response.reply
                case .devAPI:
                    throw DevGateway.Failure.unavailable
                }
                turn.reply = reply
                turn.action = reply.actionName
                let kind: PipPlaygroundEvent.Kind
                switch reply {
                case .lookup, .log, .correct: kind = .tool
                case .message, .clarification: kind = .app
                }
                recorder.record(.init(kind: kind, name: reply.actionName, status: "Proposed", detail: nil))
                let before = Dictionary(store.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                try PipConversation.finish(reply, in: store, line: line, replyID: placeholder.id)
                turn.outcome = .applied
                turn.confirmedChanges = store.entries.filter { before[$0.id] != $0 }
                let count = turn.confirmedChanges.count
                recorder.record(.init(kind: kind, name: reply.actionName, status: "Applied",
                                      detail: count > 0 ? "\(count) confirmed care changes" : nil))
            }
        } catch {
            let rejected = error is PipConversation.Failure
            turn.outcome = rejected ? .rejected : .failed
            turn.error = (error as? LocalizedError)?.errorDescription
                ?? (rejected ? "App rejected the proposed care write." : "The turn could not complete.")
            recorder.record(.init(kind: rejected ? .tool : .app, name: turn.action ?? "Complete turn",
                                  status: rejected ? "Rejected" : "Failed", detail: turn.error))
            if gateway != nil, let message = turn.error {
                try store.updateReply(placeholder.id, text: message, agentAction: "devAPIReply", outcome: .failed)
            } else {
                try PipConversation.fail(in: store, replyID: placeholder.id)
            }
        }
        let capture = recorder.snapshot()
        turn.generations = capture.stages
        turn.incompleteTrace = capture.omitted
        turn.visibleReply = store.chatLine(placeholder.id)?.text
        turn.events = recorder.activity()
        turn.milliseconds = PlaygroundHTTP.milliseconds(since: started)
        return turn
    }

    private static func gatewayConfig(_ command: Command) throws -> (catalog: DevGateway.Catalog, token: String, model: String?) {
        guard let catalog = DevGateway.Catalog.bundled else { throw DevGateway.Failure.unavailable }
        if let model = command.apiModel, !catalog.models.contains(model) {
            throw DevGateway.Failure.unknownModel
        }
        return (catalog, try DevGateway.token(command.accessToken), command.apiModel)
    }
}
