import Foundation

struct DevGateway {
    struct Catalog: Codable, Sendable {
        let endpoint: URL
        let models: [String]

        static let bundled: Catalog? = {
            guard let url = Bundle.main.url(forResource: "dev-turn-api", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let config = try? JSONDecoder().decode(Self.self, from: data),
                  config.endpoint.scheme == "https", config.endpoint.user == nil,
                  config.endpoint.password == nil, config.endpoint.query == nil,
                  config.endpoint.fragment == nil, !config.models.isEmpty
            else { return nil }
            return config
        }()
    }

    struct Input: Encodable, Sendable {
        let turnId: String
        let input: String
        let model: String?
    }

    struct Attempt: Encodable, Sendable {
        let status: Int
        let milliseconds: Int
        let requestID: String?
        let retryAfter: Int?
        let errorCode: String?
    }

    private struct Output: Decodable {
        let turnId: String
        let output: String?
    }

    private struct Failed: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }

    enum Failure: LocalizedError {
        case unavailable, unknownModel, missingToken, invalidToken, invalidResponse, pending
        case service(Attempt)

        var errorDescription: String? {
            switch self {
            case .unavailable: "The Dev API model catalog is unavailable."
            case .unknownModel: "Choose a model listed in OpenAPI."
            case .missingToken: "Enter a signed-in dev access token to use Dev API."
            case .invalidToken: "Enter an access token as a single line."
            case .invalidResponse: "The Dev API returned an invalid response."
            case .pending: "The Dev API turn was still running when the retry window ended."
            case .service(let attempt):
                switch attempt.status {
                case 401: "Dev API rejected the access token (HTTP 401)."
                case 403:
                    if attempt.errorCode == "input_rejected" {
                        "Dev API rejected the prompt (HTTP 403)."
                    } else {
                        "Dev API denied access (HTTP 403). Check the dev access token."
                    }
                case 429:
                    if let delay = attempt.retryAfter {
                        "Dev API rate limit reached (HTTP 429). Retry after \(delay) seconds."
                    } else {
                        "Dev API rate limit reached (HTTP 429)."
                    }
                default: "Dev API returned HTTP \(attempt.status)."
                }
            }
        }
    }

    static var configuredToken: String? { ProcessInfo.processInfo.environment["AGENTBABY_DEV_ACCESS_TOKEN"] }

    static func token(_ supplied: String?) throws -> String {
        let trimmed = supplied?.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = trimmed.flatMap { $0.isEmpty ? nil : $0 } ?? configuredToken
        guard let token, !token.isEmpty else { throw Failure.missingToken }
        guard token.utf8.count <= 8192 && token.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw Failure.invalidToken }
        return token
    }

    @MainActor
    static func invoke(_ input: Input, endpoint: URL, token: String, onAttempt: (Attempt) -> Void) async throws -> String {
        var request = URLRequest(url: endpoint, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(input)
        let retryDeadline = ContinuousClock.now.advanced(by: .seconds(12))

        // Keep the same request object, including its encoded body, for each pending replay.
        for index in 0..<3 {
            let started = ContinuousClock.now
            let (data, response) = try await PlaygroundHTTP.exchange(request, timeout: 12)
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            let errorCode = ((try? JSONDecoder().decode(Failed.self, from: data))?.error.code)
                .flatMap { code in
                    code.count <= 64 && code.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
                        ? code : nil
                }
            let attempt = Attempt(status: response.statusCode, milliseconds: PlaygroundHTTP.milliseconds(since: started),
                                  requestID: response.value(forHTTPHeaderField: "x-agentbaby-request-id"),
                                  retryAfter: retryAfter, errorCode: errorCode)
            onAttempt(attempt)

            guard [200, 202].contains(attempt.status) else { throw Failure.service(attempt) }
            guard let reply = try? JSONDecoder().decode(Output.self, from: data), reply.turnId == input.turnId
            else { throw Failure.invalidResponse }
            if attempt.status == 200 {
                guard let output = reply.output, !output.isEmpty else { throw Failure.invalidResponse }
                return output
            }

            let delay = max(1, retryAfter ?? 1)
            guard index < 2, delay <= 12, ContinuousClock.now.advanced(by: .seconds(delay)) < retryDeadline
            else { throw Failure.pending }
            try await Task.sleep(for: .seconds(delay))
        }
        throw Failure.pending
    }
}
