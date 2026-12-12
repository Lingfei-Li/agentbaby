import Foundation
import SQLite3

private struct CheckFailure: Error { let message: String }

private func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw CheckFailure(message: message) }
}

private actor Gate {
    let arrivals = AsyncStream<Void>.makeStream()
    let releases = AsyncStream<Void>.makeStream()

    func enter() async {
        var wait = releases.stream.makeAsyncIterator()
        arrivals.continuation.yield()
        _ = await wait.next()
    }
}

private final class HeldResponse: URLProtocol, @unchecked Sendable {
    static let gate = Gate()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Task {
            await Self.gate.enter()
            guard let url = request.url else { return }
            if url.path == "/fail" {
                client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            } else {
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(#"{"example":"inflight"}"#.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    override func stopLoading() {}
}

private struct HeldProvider: PipReplyProvider {
    let gate: Gate
    func reply(to request: PipRequest) async throws -> PipReply {
        await gate.enter()
        return .message("synthetic paused provider")
    }
}

private struct OversizeProvider: PipReplyProvider {
    func reply(to request: PipRequest) async throws -> PipReply {
        .message(String(repeating: "x", count: 100_000))
    }
}

@main
struct HealthChecks {
    @MainActor static func main() async throws {
        try await activity()
        try await traces()
        try await storage()
        try healthFields()
        print("Passed Debug health diagnostics, activity redaction and clear race, trace retention, and storage checks.")
    }

    @MainActor private static func activity() async throws {
        let log = DebugActivity.shared
        log.clear()
        log.record(.database, "Redaction", [
            "nested": [
                ["url": "https://syntheticUser:syntheticPassword@example.invalid/item#syntheticFragment"],
                ["url": "https://example.invalid/item?signature=syntheticSignature&region=US&locale=en-US"],
                ["url": "https://example.invalid/item?region=syntheticRegion&locale=syntheticLocale"],
                ["accessToken": "syntheticToken"]
            ]
        ])
        let payload = log.entries[0].payload
        for secret in ["syntheticUser", "syntheticPassword", "syntheticFragment", "syntheticToken",
                       "syntheticSignature", "syntheticRegion", "syntheticLocale"] {
            try check(!payload.contains(secret), "activity retained \(secret)")
        }
        try check(payload.contains("region=US&locale=en-US") && payload.contains("[redacted]"), "preserve safe fields")
        let giant = String(repeating: "a", count: 4_000_000)
        let start = ContinuousClock.now
        for _ in 0..<100 {
            let rendered = DebugActivity.pretty(["value": giant])
            try check(rendered == DebugActivity.LimitedPayload.omission, "enforce text budget before formatting")
        }
        print(String(format: "Host 100 rejections of 4 MB input %.2f ms", HealthDiagnostics.milliseconds(start)))
        var deep: Any = NSNull()
        for _ in 0..<30 { deep = [deep] }
        let nested = DebugActivity.pretty(deep)
        try check(nested == DebugActivity.LimitedPayload.omission, "enforce recursion budget")
        for number in 0..<102 { log.record(.database, "Entry \(number)", [:]) }
        try check(log.entries.count == 100 && log.entries.last?.title == "Entry 2", "activity entry bound")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HeldResponse.self]
        let session = URLSession(configuration: configuration)
        var arrivals = HeldResponse.gate.arrivals.stream.makeAsyncIterator()
        for path in ["success", "fail"] {
            let request = URLRequest(url: URL(string: "https://fixture.invalid/\(path)")!)
            let task = Task { try await DebugActivity.send(request, using: session) }
            _ = await arrivals.next()
            log.clear()
            log.record(.database, "New session", [:])
            HeldResponse.gate.releases.continuation.yield()
            do {
                _ = try await task.value
                try check(path == "success", "expected transport failure")
            } catch is URLError {
                try check(path == "fail", "expected a response")
            }
            try check(log.entries.map(\.title) == ["New session"], "late HTTP completion restored cleared activity")
        }
        let request = URLRequest(url: URL(string: "https://fixture.invalid/account")!)
        let task = Task { try await DebugActivity.send(request, using: session, accountAction: "Test account") }
        _ = await arrivals.next()
        HeldResponse.gate.releases.continuation.yield()
        _ = try await task.value
        try check(log.entries[0].payload.contains("[redacted account payload]"), "account payload redacted")
        try check(!log.entries[0].payload.contains("inflight"), "account response was exposed")
        session.finishTasksAndInvalidate()
    }

    @MainActor private static func traces() async throws {
        let log = PipTraceLog.shared
        log.clear()
        let gate = Gate()
        let request = PipRequest(conversation: [], lastEntryKind: nil)
        let paused = Task { try await log.reply(using: HeldProvider(gate: gate), to: request, id: UUID(), source: "Test") }
        var arrivals = gate.arrivals.stream.makeAsyncIterator()
        _ = await arrivals.next()
        log.clear()
        gate.releases.continuation.yield()
        _ = try await paused.value
        try check(log.entries.isEmpty, "late provider completion restored a cleared trace")
        let provider = OversizeProvider()
        for _ in 0..<51 {
            _ = try await log.reply(using: provider, to: request, id: UUID(), source: "Test")
        }
        try check(log.entries.count == 50, "trace count")
        try check(log.entries.allSatisfy { $0.omitted != nil && $0.json.utf8.count <= 65_536 && $0.result == nil },
                  "oversize trace retained raw output")
    }

    @MainActor private static func storage() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let blockingFile = directory.appending(path: "blocking")
        try Data().write(to: blockingFile)
        let unavailable = CareStore(storageDirectory: blockingFile)
        let startup = HealthDiagnostics.snapshot().last { $0.stage == .directory }
        try check(unavailable.unavailable && startup?.outcome == .failed && startup?.failure?.kind == .file,
                  "startup directory failure lacks classification")
        do {
            _ = try unavailable.recentChat(limit: 1)
            throw CheckFailure(message: "unavailable read treated as empty")
        } catch let error as NSError where error.domain == NSCocoaErrorDomain {
            try check(startup?.failure?.code == error.code, "read replaced original startup error")
        }

        let boundedDirectory = directory.appending(path: "bounded-write")
        let boundedStore = CareStore(storageDirectory: boundedDirectory)
        var large = CareEntry(kind: .diaper)
        large.notes = String(repeating: "PRIVATE_NOTE_MARKER", count: 100_000)
        let draft = ChatLine(caregiver: false, text: "Synthetic draft", pendingEntries: [large])
        try boundedStore.appendChat([draft])
        try check(DebugActivity.shared.entries.first?.payload.contains("Large write") == true,
                  "large nested draft was serialized for activity")
        try check(boundedStore.chatLine(draft.id)?.pendingEntries == [large], "debug limit changed saved draft")
        try boundedStore.save([large])
        let largeWrite = DebugActivity.shared.entries.first?.payload ?? ""
        try check(largeWrite.contains("Large write") && !largeWrite.contains("PRIVATE_NOTE_MARKER"),
                  "oversize note was retained in activity")
        try check(CareStore(storageDirectory: boundedDirectory).entries == [large], "debug limit changed persisted note")

        let file = directory.appending(path: CareDatabase.filename)
        let store = CareStore(storageDirectory: directory)
        let span = HealthDiagnostics.begin(.turn)
        let expectedCode = Int(SQLITE_CONSTRAINT)
        try sql(file, "CREATE TRIGGER synthetic_abort BEFORE INSERT ON care_events WHEN (SELECT COUNT(*) FROM care_events) > 0 BEGIN SELECT RAISE(ABORT, 'PRIVATE_SQL_ERROR_MARKER'); END")
        do {
            try HealthDiagnostics.$turn.withValue(span) {
                try store.save([CareEntry(kind: .bottle), CareEntry(kind: .diaper)])
            }
            throw CheckFailure(message: "failed save reported success")
        } catch let failure as CareDatabase.Failure { try check(Int(failure.code) & 0xff == expectedCode, "original SQLite failure") }
        let failed = HealthDiagnostics.snapshot().filter { $0.id == span.id }
        try check(failed.contains { $0.stage == .rollback && $0.outcome == .success }, "rollback missing")
        try check(failed.contains { $0.stage == .write && $0.outcome == .failed && $0.failure?.kind == .sqlite }, "failed write missing")
        try check(!failed.contains { $0.outcome == .committed || $0.stage == .applied }, "failed write claimed commit")
        try check(store.entries.isEmpty && CareStore(storageDirectory: directory).entries.isEmpty, "failed write partially applied")

        try sql(file, "DROP TRIGGER synthetic_abort")
        let seed = try CareDatabase(file: file)
        let rows = 12_000
        try seed.transaction {
            for index in 0..<rows {
                try seed.insertChat(.init(caregiver: index.isMultiple(of: 2), text: "Synthetic row \(index)"))
            }
        }
        let start = ContinuousClock.now
        let collections = try await store.inspectLedger()
        let readMilliseconds = HealthDiagnostics.milliseconds(start)
        guard let conversation = collections.first(where: { $0.records.count == rows }) else {
            throw CheckFailure(message: "inspector dropped rows")
        }
        let formatting = ContinuousClock.now
        for record in conversation.records.prefix(20) {
            guard case .json(let encode) = record.contents else { throw CheckFailure(message: "expected JSON") }
            let rendered = try InspectorRecord.format(encode)
            try check(rendered.contains("Synthetic row"), "missing synthetic record fields")
        }
        print(String(format: "Host 12,000 rows read and prepared %.2f ms, 20 record details %.2f ms",
                     readMilliseconds, HealthDiagnostics.milliseconds(formatting)))
        try sql(file, "INSERT INTO chat (id, sent_at, caregiver, text) VALUES ('oversized', 0, 0, hex(zeroblob(300000)))")
        do {
            _ = try await store.inspectLedger()
            throw CheckFailure(message: "inspector exceeded its row byte budget")
        } catch {
            try check(CareDatabase.diagnosticFailure(error).kind == .limit, "inspector budget must return safe limit code")
        }
        try sql(file, "ALTER TABLE chat RENAME TO synthetic_hidden_chat")
        do {
            _ = try store.recentChat(limit: 1)
            throw CheckFailure(message: "SQLite read error treated as empty chat")
        } catch is CareDatabase.Failure {}
        try check(HealthDiagnostics.snapshot().contains { $0.operation == .storageRead && $0.stage == .chat && $0.failure?.kind == .sqlite },
                  "SQLite read error missing")
        try sql(file, "PRAGMA user_version = 99")
        try check(CareStore(storageDirectory: directory).unavailable, "unsupported schema opened")
        try check(HealthDiagnostics.snapshot().contains { $0.operation == .storageStartup && $0.stage == .migration && $0.failure?.kind == .sqlite },
                  "migration error missing")
    }

    private static func healthFields() throws {
        let marker = "UNTRUSTED_PRIVATE_ERROR_MARKER"
        let untrusted = NSError(domain: marker, code: 7123, userInfo: [NSLocalizedDescriptionKey: marker])
        let safe = HealthDiagnostics.Failure.classify(untrusted)
        try check(safe.kind == .unknown && safe.code == nil && !safe.label.contains(marker), "untrusted error escaped")
        try check(HealthDiagnostics.ErrorClass.gateway(marker) == .service, "gateway error was not allowlisted")
        try check(HealthDiagnostics.ErrorClass.cognito(marker) == .service, "Cognito error was not allowlisted")
        try check(HealthDiagnostics.ErrorClass.gateway("model_unavailable") == .provider, "known gateway provider error")
        try check(HealthDiagnostics.ErrorClass.cognito("CodeMismatchException") == .verification, "known Cognito verification error")
        let ids = (0..<300).map { _ in
            let span = HealthDiagnostics.begin(.app)
            span.record(.active)
            return span.id
        }
        try check(HealthDiagnostics.snapshot().map(\.id) == Array(ids.suffix(256)), "ring exceeded its bound or lost order")
    }

    private static func sql(_ file: URL, _ statement: String) throws {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        try check(sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, "fixture SQLite open")
        try check(sqlite3_exec(handle, statement, nil, nil, nil) == SQLITE_OK, "fixture SQL execution")
    }
}
