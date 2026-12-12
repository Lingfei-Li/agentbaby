#if DEBUG
import Foundation
import CryptoKit

/// Holds the exact request bytes for the lifetime of one dev turn.
struct SyntheticPipTurn {
    static let fixture = "Explain how a prism separates white light."
    let id: String
    let body: Data
    let expiresAt: Date

    init() throws {
        id = UUID().uuidString.lowercased()
        body = try JSONEncoder().encode(["turnId": id, "input": Self.fixture])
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
    private static let base = URL(string: "https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com")!
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        return URLSession(configuration: config, delegate: DevRedirectPolicy(), delegateQueue: nil)
    }()
    private let transport: Transport
    init(transport: @escaping Transport = { try await DebugActivity.send($0, using: Self.session) }) {
        self.transport = transport
    }

    static var tester: Self {
        Self { try await Self.session.data(for: $0) }
    }

    func invoke(_ test: DevAPITestRequest, token: String = "") async throws -> DevAPITestExchange {
        let request = try test.urlRequest(base: Self.base, token: token)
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
        let request = URLRequest(url: Self.base.appending(path: "health"))
        let (data, response) = try await transport(request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              try JSONDecoder().decode([String: String].self, from: data)["status"] == "ok"
        else { throw DevPipError.invalidResponse }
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
        let url = Self.base.appending(path: "v1/content/manifest")
            .appending(queryItems: [.init(name: "region", value: "US"), .init(name: "locale", value: "en-US")])
        let (data, response) = try await transport(URLRequest(url: url))
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw DevPipError.invalidResponse }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let bundle = manifest.bundle
        guard manifest.schemaVersion == 1, manifest.status == "synthetic", manifest.region == "US",
              manifest.locale == "en-US", bundle.schemaVersion == 1, bundle.expiresInSeconds == 300,
              bundle.sha256.utf8.count == 64, bundle.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              bundle.url.scheme == "https", bundle.url.host != nil, bundle.url.user == nil, bundle.url.password == nil
        else { throw DevPipError.invalidResponse }
        let (bytes, artifactResponse) = try await transport(URLRequest(url: bundle.url))
        try Task.checkCancellation()
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard (artifactResponse as? HTTPURLResponse)?.statusCode == 200, digest == bundle.sha256
        else { throw DevPipError.invalidResponse }
    }

    /// A pending turn can outlive a disconnection. Only replay the original envelope.
    func run(_ turn: SyntheticPipTurn, token: String) async throws -> Result {
        guard !token.isEmpty else { throw DevPipError.missingToken }
        var request = URLRequest(url: Self.base.appending(path: "v1/agent/turns"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.httpBody = turn.body
        for poll in 0...3 {
            try Task.checkCancellation()
            guard Date() < turn.expiresAt else { throw DevPipError.expired }
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw DevPipError.invalidResponse }
            let decoder = JSONDecoder()
            switch http.statusCode {
            case 200:
                struct Output: Decodable { let turnId, output: String }
                let value = try decoder.decode(Output.self, from: data)
                guard value.turnId == turn.id, !value.output.isEmpty else { throw DevPipError.invalidResponse }
                return .completed(value.output)
            case 202:
                struct Pending: Decodable { let turnId: String }
                guard try decoder.decode(Pending.self, from: data).turnId == turn.id else {
                    throw DevPipError.invalidResponse
                }
                try await Task.sleep(for: .seconds(1))
                if poll == 3 { return .pending }
            default:
                struct Failure: Decodable { struct Detail: Decodable { let code: String }; let error: Detail }
                let code = (try? decoder.decode(Failure.self, from: data))?.error.code
                let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                throw DevPipError.service(http.statusCode, code, retryAfter: delay)
            }
        }
        return .pending
    }
}
#endif
