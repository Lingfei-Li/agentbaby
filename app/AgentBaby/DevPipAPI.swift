#if DEBUG
import Foundation
import CryptoKit

/// Holds the exact request bytes for the lifetime of one dev turn.
struct SyntheticPipTurn {
    static let fixture = "Explain how a prism separates white light."
    let id: String
    let model: DevAPITestRequest.Model
    let body: Data
    let expiresAt: Date

    init(model: DevAPITestRequest.Model = .serverDefault) throws {
        id = UUID().uuidString.lowercased()
        self.model = model
        var envelope = ["turnId": id, "input": Self.fixture]
        if model != .serverDefault { envelope["model"] = model.rawValue }
        body = try JSONEncoder().encode(envelope)
        expiresAt = Date().addingTimeInterval(600)
    }
}

enum DevPipError: Error {
    case missingToken, invalidResponse, expired
    case service(Int, String?, retryAfter: TimeInterval?)
}

private final class DevRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct DevPipAPI {
    enum Result { case completed(String), pending }
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)
    static let origin = URL(string: "https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com")!
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        return URLSession(configuration: config, delegate: DevRedirectPolicy(), delegateQueue: nil)
    }()
    private let transport: Transport
    init(transport: @escaping Transport = { request in
        if request.url?.path.hasPrefix("/v1/guest/") == true {
            return try await Self.session.data(for: request)
        }
        return try await DebugActivity.send(request, using: Self.session)
    }) {
        self.transport = transport
    }

    static var tester: Self {
        Self { try await Self.session.data(for: $0) }
    }

    func invoke(_ test: DevAPITestRequest, token: String = "") async throws -> DevAPITestExchange {
        let request = try test.urlRequest(base: Self.origin, token: token)
        try Task.checkCancellation()
        let started = ContinuousClock.now
        let result = try? await transport(request)
        let duration = started.duration(to: .now).components
        try Task.checkCancellation()
        let milliseconds = Int(duration.seconds * 1_000 + duration.attoseconds / 1_000_000_000_000_000)
        let response = result.flatMap { data, response in
            (response as? HTTPURLResponse).map { DevAPITestResponse(http: $0, data: data) }
        }
        return DevAPITestExchange(request: .init(request), response: response, elapsedMilliseconds: milliseconds)
    }

    func checkHealth() async throws {
        let request = URLRequest(url: Self.origin.appending(path: "health"))
        let span = HealthDiagnostics.begin(.devHealth)
        let (data, response, _) = try await requestOutcome(request, observing: span, attempt: 1)
        try span.measure(.verify, classify: Self.diagnosticFailure) {
            guard response.statusCode == 200,
                  try JSONDecoder().decode([String: String].self, from: data)["status"] == "ok"
            else { throw DevPipError.invalidResponse }
        }
    }

    /// Verify the exact delivery fixture without exposing its signed URL or using it as guidance.
    func verifyManifest() async throws {
        struct Bundle: Decodable {
            let schemaVersion, expiresInSeconds: Int
            let sha256: String
            let url: URL
        }
        struct Manifest: Decodable {
            let schemaVersion: Int
            let region, locale, status: String
            let bundle: Bundle
        }
        let url = Self.origin.appending(path: "v1/content/manifest")
            .appending(queryItems: [.init(name: "region", value: "US"), .init(name: "locale", value: "en-US")])
        let span = HealthDiagnostics.begin(.devManifest)
        let (data, response, _) = try await requestOutcome(URLRequest(url: url), observing: span, attempt: 1)
        let bundle = try span.measure(.verify, classify: Self.diagnosticFailure) {
            guard response.statusCode == 200 else { throw DevPipError.invalidResponse }
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            let bundle = manifest.bundle
            guard manifest.schemaVersion == 1, manifest.status == "synthetic", manifest.region == "US",
                  manifest.locale == "en-US", bundle.schemaVersion == 1, bundle.expiresInSeconds == 300,
                  bundle.sha256.utf8.count == 64, bundle.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  bundle.url.scheme == "https", bundle.url.host != nil, bundle.url.user == nil, bundle.url.password == nil
            else { throw DevPipError.invalidResponse }
            return bundle
        }
        let (bytes, artifactResponse, _) = try await requestOutcome(URLRequest(url: bundle.url), observing: span, attempt: 2)
        try span.measure(.verify, classify: Self.diagnosticFailure) {
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            guard artifactResponse.statusCode == 200, digest == bundle.sha256 else { throw DevPipError.invalidResponse }
        }
    }

    struct GuestCredential: Decodable {
        let accessToken: String
        let tokenType: String
        let expiresInSeconds: TimeInterval
    }

    func guestChallenge() async throws -> String {
        struct Challenge: Decodable { let challenge: String; let expiresInSeconds: Int }
        let reply: Challenge = try await guestRequest("v1/guest/challenges")
        guard reply.expiresInSeconds == 120,
              reply.challenge.utf8.count == 43,
              reply.challenge.utf8.allSatisfy({
                  (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
              })
        else { throw DevPipError.invalidResponse }
        return reply.challenge
    }

    func exchangeGuestProof(challenge: String, keyID: String, kind: GuestProofKind, proof: Data) async throws -> GuestCredential {
        let body = try JSONEncoder().encode([
            "challenge": challenge, "keyId": keyID, "proofType": kind.rawValue, "proof": proof.base64EncodedString()
        ])
        let reply: GuestCredential = try await guestRequest("v1/guest/sessions", body: body)
        guard reply.tokenType == "Bearer", reply.expiresInSeconds == 600, !reply.accessToken.isEmpty
        else { throw DevPipError.invalidResponse }
        return reply
    }

    private func guestRequest<Value: Decodable>(_ path: String, body: Data? = nil) async throws -> Value {
        try Task.checkCancellation()
        var request = URLRequest(url: Self.origin.appending(path: path))
        request.httpMethod = "POST"
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await transport(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw DevPipError.invalidResponse }
        guard http.statusCode == 201 else { throw Self.serviceError(http, data: data) }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private static func serviceError(_ response: HTTPURLResponse, data: Data) -> DevPipError {
        struct Failure: Decodable { struct Detail: Decodable { let code: String }; let error: Detail }
        let code = (try? JSONDecoder().decode(Failure.self, from: data))?.error.code
        let delay = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
        return .service(response.statusCode, code, retryAfter: delay)
    }

    /// A pending turn can outlive a disconnection. Only replay the original envelope.
    func run(_ turn: SyntheticPipTurn, token: String) async throws -> Result {
        let span = HealthDiagnostics.begin(.devTurn)
        do {
            return try await run(turn, token: token, observing: span)
        } catch {
            let failure = Self.diagnosticFailure(error)
            span.record(.finished, failure.kind == .cancellation ? .cancelled : .failed, failure: failure)
            throw error
        }
    }

    private func run(_ turn: SyntheticPipTurn, token: String, observing span: HealthDiagnostics.Span) async throws -> Result {
        guard !token.isEmpty else { throw DevPipError.missingToken }
        var request = URLRequest(url: Self.origin.appending(path: "v1/agent/turns"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.httpBody = turn.body
        for poll in 0...3 {
            try Task.checkCancellation()
            guard Date() < turn.expiresAt else { throw DevPipError.expired }
            let (data, http, _) = try await requestOutcome(request, observing: span, attempt: poll + 1)
            let decoder = JSONDecoder()
            switch http.statusCode {
            case 200:
                struct Output: Decodable { let turnId, output: String }
                let output = try span.measure(.verify, classify: Self.diagnosticFailure) {
                    let value = try decoder.decode(Output.self, from: data)
                    guard value.turnId == turn.id, !value.output.isEmpty else { throw DevPipError.invalidResponse }
                    return value.output
                }
                span.record(.finished)
                return .completed(output)
            case 202:
                struct Pending: Decodable { let turnId: String }
                try span.measure(.verify, classify: Self.diagnosticFailure) {
                    guard try decoder.decode(Pending.self, from: data).turnId == turn.id else { throw DevPipError.invalidResponse }
                }
                let start = ContinuousClock.now
                span.record(.retry, .started, attempt: poll + 1, value: 1_000)
                do {
                    try await Task.sleep(for: .seconds(1))
                    span.record(.retry, since: start, attempt: poll + 1, value: 1_000)
                } catch {
                    span.record(.retry, .cancelled, since: start, attempt: poll + 1, value: 1_000)
                    throw error
                }
                if poll == 3 {
                    span.record(.finished, .pending)
                    return .pending
                }
            default:
                throw Self.serviceError(http, data: data)
            }
        }
        return .pending
    }

    private func requestOutcome(_ request: URLRequest, observing span: HealthDiagnostics.Span,
                                attempt: Int) async throws -> (Data, HTTPURLResponse, String?) {
        let start = ContinuousClock.now
        span.record(.attempt, .started, attempt: attempt)
        do {
            try Task.checkCancellation()
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw DevPipError.invalidResponse }
            struct Failure: Decodable { struct Detail: Decodable { let code: String }; let error: Detail }
            let status = http.statusCode
            let succeeded = status == 200 || status == 202
            let code = succeeded ? nil : (try? JSONDecoder().decode(Failure.self, from: data))?.error.code
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            let retryMilliseconds = retry.flatMap { (0...600).contains($0) ? Int($0 * 1_000) : nil }
            span.record(.response, status == 202 ? .pending : (succeeded ? .success : .failed),
                        since: start, failure: succeeded ? nil : .init(kind: .gateway(code)), status: status,
                        attempt: attempt, value: retryMilliseconds)
            return (data, http, code)
        } catch {
            let failure = Self.diagnosticFailure(error)
            span.record(.attempt, failure.kind == .cancellation ? .cancelled : .failed, since: start, failure: failure, attempt: attempt)
            throw error
        }
    }

    private static func diagnosticFailure(_ error: Error) -> HealthDiagnostics.Failure {
        switch error as? DevPipError {
        case .missingToken: .init(kind: .authentication)
        case .invalidResponse: .init(kind: .invalidResponse)
        case .expired: .init(kind: .timeout)
        case .service(_, let code, _): .init(kind: .gateway(code))
        case nil: .classify(error)
        }
    }

}
#endif
