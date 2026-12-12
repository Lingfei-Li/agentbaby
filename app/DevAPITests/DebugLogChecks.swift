import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Run with swiftc -DDEBUG app/AgentBaby/{DebugActivityLog,HealthDiagnostics}.swift app/DevAPITests/DebugLogChecks.swift -o /tmp/debug-log-checks
@main
struct DebugLogChecks {
    struct Failure: Error { let message: String }

    static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(message: message) }
    }

    @MainActor static func main() async throws {
        let log = DebugActivity.shared
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LogFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        func send(_ path: String, accountAction: String? = nil) async throws {
            let request = URLRequest(url: URL(string: "https://example.invalid/" + path)!)
            _ = try await DebugActivity.send(request, using: session, accountAction: accountAction)
        }

        for (status, level) in [(200, DebugActivity.Level.info), (302, .warning), (429, .warning), (503, .error)] {
            try await send(String(status))
            try check(log.entries.first?.category == .api && log.entries.first?.level == level, "Wrong level for HTTP \(status)")
        }
        do {
            try await send("cancel")
            throw Failure(message: "Cancellation should still reach the caller")
        } catch is URLError {
            try check(log.entries.first?.level == .warning, "Cancellation should be a warning")
        }
        do {
            try await send("offline")
            throw Failure(message: "Transport failure should still reach the caller")
        } catch is URLError {
            try check(log.entries.first?.level == .error, "Offline transport should be an error")
        }

        try await send("200", accountAction: "Account fixture")
        let account = log.entries.first?.payload ?? ""
        try check(account.contains("[redacted account payload]") && !account.contains("fixture value"), "Account body was retained")
        let url = DebugActivity.pretty(["url": "https://fixture:private@example.invalid/path#fragment"])
        try check(!url.contains("private") && !url.contains("fragment"), "URL without query retained credentials or fragment")

        try await send("clear")
        try check(log.entries.isEmpty, "An HTTP completion repopulated the cleared log")
        try await send("200")
        try check(log.entries.count == 1, "A request started after clearing was lost")
        let exchangeSession = log.session
        log.clear()
        log.recordHTTPExchange("Manual request", status: 429, payload: "Raw response", session: exchangeSession)
        try check(log.entries.isEmpty, "An old manual request repopulated the cleared log")
        log.recordHTTPExchange("Manual request", status: 429, payload: "Raw response", session: log.session)
        try check(log.entries.first?.level == .warning && log.entries.first?.payload == "Raw response", "Manual response level or raw payload changed")
        for number in 1...101 {
            log.record(.database, "Event \(number)", [:])
        }
        try check(log.entries.count == 100 && log.entries.first?.title == "Event 101", "Unexpected log order or retention")
        print("Passed severity, account and URL redaction, in-flight clear, and retention checks.")
    }
}

private final class LogFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Task { @MainActor in
            let url = request.url!
            let path = url.lastPathComponent
            if path == "clear" { DebugActivity.shared.clear() }
            if path == "cancel" || path == "offline" {
                client?.urlProtocol(self, didFailWithError: URLError(path == "cancel" ? .cancelled : .notConnectedToInternet))
                return
            }
            let response = HTTPURLResponse(url: url, statusCode: Int(path) ?? 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"data":"fixture value"}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
