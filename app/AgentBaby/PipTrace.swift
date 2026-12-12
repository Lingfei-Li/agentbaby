import Foundation
#if DEBUG
import Observation
import SwiftUI
#endif

enum PipTraceOutcome: String, Encodable {
    case providerReturned = "Provider returned"
    case providerFailed = "Provider failed"
    case pending = "Pending"
    case completed = "Completed"
    case failed = "Failed"
    case discarded = "Discarded"
    case cancelled = "Cancelled"
    case requestFailed = "Request failed"

    #if DEBUG
    var level: DebugActivity.Level {
        switch self {
        case .providerReturned, .pending, .completed: .info
        case .discarded, .cancelled: .warning
        case .providerFailed, .failed, .requestFailed: .error
        }
    }
    #endif
}

#if DEBUG || PIP_PLAYGROUND

private struct TraceBudget {
    static let maximumBytes = 65_536
    private var remaining = maximumBytes

    mutating func include(_ text: String?) -> Bool {
        guard let text else { return true }
        let bytes = text.utf8.prefix(remaining + 1).count
        guard bytes <= remaining else { return false }
        remaining -= bytes
        return true
    }

    mutating func include(_ values: [String]) -> Bool {
        guard values.count <= 32 else { return false }
        for value in values where !include(value) { return false }
        return true
    }

    mutating func include(_ turns: [PipRequest.Turn]) -> Bool {
        #if PIP_PLAYGROUND
        guard turns.count <= 128 else { return false }
        #else
        guard turns.count <= 32 else { return false }
        #endif
        for turn in turns where !include(turn.text) { return false }
        return true
    }

    mutating func include(_ result: PipReply?) -> Bool {
        let entries: [PipCareDetails]
        switch result {
        case .message(let text), .clarification(let text): return include(text)
        case .log(let details): entries = details
        case .correct(let detail): entries = [detail]
        case .lookup, nil: return true
        }
        guard entries.count <= 32 else { return false }
        for entry in entries {
            guard include(entry.milk), include(entry.side) else { return false }
        }
        return true
    }

    mutating func include(_ stage: PipGenerationTrace) -> Bool {
        include(stage.systemPrompt) && include(stage.messages) && include(stage.choices ?? [])
            && include(stage.grammar) && include(stage.output)
    }
}

struct PipGenerationTrace: Encodable, Sendable {
    let stage: String
    let model: String
    let systemPrompt: String
    let messages: [PipRequest.Turn]
    let choices: [String]?
    let grammar: String?
    let generationLimit: Int
    let contextWindow: Int
    let elapsedMilliseconds: Double
    let includedMessages: Int?
    let promptTokens: Int?
    let output: String?
    #if PIP_PLAYGROUND
    let sampler = "greedy"
    #endif
}

#if PIP_PLAYGROUND
struct PipPlaygroundEvent: Encodable, Sendable {
    enum Kind: String, Encodable, Sendable { case skill, model, tool, gateway, candidate, app }

    let kind: Kind
    let name: String
    let status: String
    let detail: String?
}
#endif

final class PipGenerationRecorder: @unchecked Sendable {
    @TaskLocal static var current: PipGenerationRecorder?
    private let lock = NSLock()
    private var values: [PipGenerationTrace] = []
    private var budget = TraceBudget()
    private var omitted = false
    #if PIP_PLAYGROUND
    private var events: [PipPlaygroundEvent] = []

    func record(_ event: PipPlaygroundEvent) {
        lock.withLock { events.append(event) }
    }

    func activity() -> [PipPlaygroundEvent] {
        lock.withLock { events }
    }
    #endif

    func append(_ value: PipGenerationTrace) {
        lock.withLock {
            #if PIP_PLAYGROUND
            events.append(.init(kind: .model, name: value.stage, status: value.output == nil ? "Failed" : "Returned",
                                detail: value.output.map { String($0.prefix(240)) }))
            #endif
            guard !omitted, values.count < 16, budget.include(value) else {
                omitted = true
                return
            }
            values.append(value)
        }
    }

    func snapshot() -> (stages: [PipGenerationTrace], omitted: Bool) {
        lock.withLock { (values, omitted) }
    }
}
#endif

#if DEBUG
@MainActor @Observable
final class PipTraceLog {
    struct Entry: Encodable, Identifiable {
        let id: UUID
        let date: Date
        let source: String
        let provider: String
        let request: PipRequest?
        let syntheticInput: String?
        let syntheticTurnID: String?
        let elapsedMilliseconds: Double
        let generations: [PipGenerationTrace]
        let result: PipReply?
        let remoteOutput: String?
        var outcome: PipTraceOutcome
        var omitted: String?
        var visibleReply: String?
        var error: String?

        func bounded() -> Self {
            var budget = TraceBudget()
            let fits = budget.include(request?.conversation ?? []) && budget.include(request?.composerSelections ?? [])
                && budget.include(syntheticInput) && budget.include(remoteOutput) && budget.include(result)
                && budget.include(visibleReply) && budget.include(error)
                && generations.allSatisfy { budget.include($0) }
            if fits, let data = encoded(), data.count <= TraceBudget.maximumBytes { return self }
            return .init(id: id, date: date, source: source, provider: provider, request: nil, syntheticInput: nil,
                         syntheticTurnID: nil, elapsedMilliseconds: elapsedMilliseconds, generations: [], result: nil,
                         remoteOutput: nil, outcome: outcome, omitted: "Trace exceeds 64 KiB")
        }

        private func encoded() -> Data? {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try? encoder.encode(self)
        }

        var json: String {
            guard let data = encoded() else { return "Trace unavailable." }
            return String(decoding: data, as: UTF8.self)
        }
    }

    static let shared = PipTraceLog()
    private(set) var entries: [Entry] = []
    private var session = UUID()

    func clear() {
        session = UUID()
        entries.removeAll()
    }

    private func append(_ entry: Entry, from session: UUID) {
        guard session == self.session else { return }
        entries.insert(entry.bounded(), at: 0)
        if entries.count > 50 { entries.removeLast() }
    }

    func reply(using provider: any PipReplyProvider, to request: PipRequest, id: UUID, source: String) async throws -> PipReply {
        let session = self.session
        let date = Date()
        let start = ContinuousClock.now
        let recorder = PipGenerationRecorder()
        var result: PipReply?
        var failure: String?
        var outcome = PipTraceOutcome.providerReturned
        defer {
            let captured = recorder.snapshot()
            append(Entry(id: id, date: date, source: source, provider: String(describing: type(of: provider)),
                         request: request, syntheticInput: nil, syntheticTurnID: nil,
                         elapsedMilliseconds: Self.milliseconds(since: start), generations: captured.stages, result: result,
                         remoteOutput: nil, outcome: outcome,
                         omitted: captured.omitted ? "Some generation stages exceed diagnostic limits" : nil, error: failure), from: session)
        }
        do {
            let reply = try await PipGenerationRecorder.$current.withValue(recorder) { try await provider.observedReply(to: request) }
            result = reply
            return reply
        } catch {
            failure = String(describing: error)
            outcome = Task.isCancelled || error is CancellationError ? .cancelled : .providerFailed
            throw error
        }
    }

    func finish(_ id: UUID, outcome: PipTraceOutcome, visibleReply: String? = nil, error: Error? = nil) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].outcome = outcome
        entries[index].visibleReply = visibleReply
        if let error, entries[index].error == nil { entries[index].error = String(describing: error) }
        entries[index] = entries[index].bounded()
    }

    func runSynthetic(_ turn: SyntheticPipTurn, run: () async throws -> DevPipAPI.Result) async throws -> DevPipAPI.Result {
        let session = self.session
        let date = Date()
        let start = ContinuousClock.now
        var output: String?
        var failure: String?
        var outcome = PipTraceOutcome.pending
        defer {
            append(Entry(id: UUID(), date: date, source: "Dev API", provider: "Dev Pip gateway", request: nil,
                         syntheticInput: SyntheticPipTurn.fixture, syntheticTurnID: turn.id,
                         elapsedMilliseconds: Self.milliseconds(since: start), generations: [], result: nil,
                         remoteOutput: output, outcome: outcome, error: failure), from: session)
        }
        do {
            let result = try await run()
            if case .completed(let text) = result { output = text; outcome = .completed }
            return result
        } catch {
            failure = String(describing: error)
            outcome = Task.isCancelled || error is CancellationError ? .cancelled : .requestFailed
            throw error
        }
    }

    nonisolated static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }
}

#if os(iOS)
struct PipTraceView: View {
    @State private var log = PipTraceLog.shared

    var body: some View {
        List {
            if log.entries.isEmpty {
                ContentUnavailableView("No traces yet", systemImage: "list.bullet.rectangle")
            }
            ForEach(log.entries) { entry in
                NavigationLink {
                    DeveloperTextDetail(text: entry.json, identifier: "pipTracePayload")
                        .navigationTitle("Trace").modifier(ThemedPage())
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: entry.source).font(CareTypography.headline)
                        Text(verbatim: entry.outcome.rawValue).foregroundStyle(.secondary)
                        Text(entry.date, format: .dateTime.hour().minute().second()).font(CareTypography.footnote)
                    }.frame(minHeight: 48, alignment: .leading)
                }.accessibilityIdentifier("pipTraceEntry")
            }
            if !log.entries.isEmpty {
                Button("Clear traces", role: .destructive) { log.clear() }
            }
        }
        .navigationTitle("Traces").modifier(ThemedPage())
        .developerCopyAll(disabled: log.entries.isEmpty) {
            log.entries.map(\.json).joined(separator: "\n\n")
        }
    }
}
#endif
#endif

extension PipReplyProvider {
    @MainActor
    func tracedReply(to request: PipRequest, id: UUID, source: String) async throws -> PipReply {
        #if DEBUG
        return try await PipTraceLog.shared.reply(using: self, to: request, id: id, source: source)
        #else
        return try await observedReply(to: request)
        #endif
    }

    fileprivate func observedReply(to request: PipRequest) async throws -> PipReply {
        guard let span = HealthDiagnostics.turn else { return try await reply(to: request) }
        span.record(.provider, .started)
        let start = ContinuousClock.now
        do {
            let result = try await reply(to: request)
            span.record(.provider, since: start)
            return result
        } catch {
            let failure = LocalPipModel.diagnosticFailure(error)
            span.record(.provider, failure.kind == .cancellation ? .cancelled : .failed, since: start, failure: failure)
            throw error
        }
    }
}
