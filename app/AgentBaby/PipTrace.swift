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

#if DEBUG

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
}

final class PipGenerationRecorder: @unchecked Sendable {
    @TaskLocal static var current: PipGenerationRecorder?
    private let lock = NSLock()
    private var values: [PipGenerationTrace] = []

    func append(_ value: PipGenerationTrace) { lock.withLock { values.append(value) } }
    func snapshot() -> [PipGenerationTrace] { lock.withLock { values } }
}

@MainActor @Observable
final class PipTraceLog {
    struct Entry: Encodable, Identifiable {
        let id: UUID
        let date: Date
        let source: String
        let provider: String
        var inferencePath = "local"
        var model: String? = nil
        var apiModelSelector: String? = nil
        let request: PipRequest?
        let syntheticInput: String?
        let syntheticTurnID: String?
        let elapsedMilliseconds: Double
        let generations: [PipGenerationTrace]
        let result: PipReply?
        let remoteOutput: String?
        var outcome: PipTraceOutcome
        var visibleReply: String?
        var error: String?

        var json: String {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(self) else { return "Trace unavailable." }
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
        entries.insert(entry, at: 0)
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
            let generations = recorder.snapshot()
            append(Entry(id: id, date: date, source: source, provider: String(describing: type(of: provider)),
                         model: generations.last?.model,
                         request: request, syntheticInput: nil, syntheticTurnID: nil,
                         elapsedMilliseconds: Self.milliseconds(since: start), generations: generations, result: result,
                         remoteOutput: nil, outcome: outcome, error: failure), from: session)
        }
        do {
            let reply = try await PipGenerationRecorder.$current.withValue(recorder) { try await provider.reply(to: request) }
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
    }

    func runSynthetic(_ turn: SyntheticPipTurn, source: String = "Dev API",
                      run: () async throws -> DevPipAPI.Result) async throws -> DevPipAPI.Result {
        let session = self.session
        let date = Date()
        let start = ContinuousClock.now
        var output: String?
        var failure: String?
        var outcome = PipTraceOutcome.pending
        defer {
            append(Entry(id: UUID(), date: date, source: source, provider: "Dev Pip gateway",
                         inferencePath: "api", model: turn.model.modelIdentifier,
                         apiModelSelector: turn.model == .serverDefault ? nil : turn.model.rawValue, request: nil,
                         syntheticInput: turn.input, syntheticTurnID: turn.id,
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
                        if let model = entry.model {
                            Text(verbatim: (entry.inferencePath == "api" ? "API" : "Local") + " · " + model)
                                .font(CareTypography.footnote)
                            Text("\(Int(entry.elapsedMilliseconds.rounded())) ms").font(CareTypography.footnote)
                        }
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

extension PipReplyProvider {
    @MainActor
    func tracedReply(to request: PipRequest, id: UUID, source: String) async throws -> PipReply {
        #if DEBUG
        return try await PipTraceLog.shared.reply(using: self, to: request, id: id, source: source)
        #else
        return try await reply(to: request)
        #endif
    }
}
