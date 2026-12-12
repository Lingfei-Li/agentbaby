#if DEBUG
import Foundation

enum DevAPITestEndpoint: String, CaseIterable, Identifiable {
    case health = "/health"
    case manifest = "/v1/content/manifest"
    case profile = "/v1/users/me"
    case guide = "/v1/guide/help"
    case turn = "/v1/agent/turns"

    var id: Self { self }
    var method: String { self == .guide || self == .turn ? "POST" : "GET" }
    var requiresSignIn: Bool { self != .health && self != .manifest }

    var label: LocalizedStringResource {
        switch self {
        case .health: "Health"
        case .manifest: "Content manifest"
        case .profile: "Signed-in profile"
        case .guide: "Guide help"
        case .turn: "Pip turn"
        }
    }
}

enum DevAPITestRequest {
    enum Topic: String, CaseIterable {
        case track = "track_overview"
        case draft = "draft_confirmation"
    }

    enum Model: String, CaseIterable {
        case serverDefault
        case deepSeek = "api_deepseek_v4.1_flash"
        case kimi = "kimi_k3.1_pro"

        var modelIdentifier: String {
            switch self {
            case .serverDefault, .deepSeek: "accounts/fireworks/models/deepseek-v4p1-flash"
            case .kimi: "accounts/fireworks/models/kimi-k3p1-pro"
            }
        }
    }

    enum Validation: LocalizedError {
        case manifestFields, turnID, input, bodySize

        var errorDescription: String? {
            switch self {
            case .manifestFields: String(localized: "Enter both region and locale.")
            case .turnID: String(localized: "Use 1–64 letters, digits, underscores, or hyphens for turnId.")
            case .input: String(localized: "Enter a prompt.")
            case .bodySize: String(localized: "The request body exceeds 16 KiB.")
            }
        }
    }

    case health
    case manifest(region: String, locale: String)
    case profile
    case guide(Topic)
    case turn(id: String, input: String, model: Model)

    var endpoint: DevAPITestEndpoint {
        switch self {
        case .health: .health
        case .manifest: .manifest
        case .profile: .profile
        case .guide: .guide
        case .turn: .turn
        }
    }

    func urlRequest(base: URL, token: String) throws -> URLRequest {
        var url = base.appending(path: endpoint.rawValue)
        var body: Data?
        switch self {
        case .health, .profile:
            break
        case let .manifest(region, locale):
            let region = region.trimmingCharacters(in: .whitespacesAndNewlines)
            let locale = locale.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !region.isEmpty, !locale.isEmpty else { throw Validation.manifestFields }
            url = url.appending(queryItems: [.init(name: "region", value: region), .init(name: "locale", value: locale)])
        case let .guide(topic):
            body = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "topic": topic.rawValue],
                                              options: .sortedKeys)
        case let .turn(id, input, model):
            guard id.wholeMatch(of: #/[A-Za-z0-9_-]{1,64}/#) != nil else { throw Validation.turnID }
            guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Validation.input }
            let value = (try? JSONSerialization.jsonObject(with: Data(input.utf8), options: .fragmentsAllowed)) ?? input
            var envelope: [String: Any] = ["turnId": id, "input": value]
            if model != .serverDefault { envelope["model"] = model.rawValue }
            let bytes = try JSONSerialization.data(withJSONObject: envelope, options: .sortedKeys)
            guard bytes.count <= 16_384 else { throw Validation.bodySize }
            body = bytes
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method
        if endpoint.requiresSignIn {
            guard !token.isEmpty else { throw DevPipError.missingToken }
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }
}

struct DevAPITestExchange {
    let request: Request
    let response: DevAPITestResponse?
    let elapsedMilliseconds: Int

    var requestText: String {
        ["\(request.method) \(request.url)", request.headers, request.body ?? ""].joined(separator: "\n\n")
    }

    var responseText: String {
        var parts = ["Total response time: \(elapsedMilliseconds) ms"]
        if let response {
            parts.append(contentsOf: ["HTTP \(response.status)", response.headers, response.rawBody])
        } else {
            parts.append("No HTTP response")
        }
        return parts.joined(separator: "\n\n")
    }

    struct Request {
        let method: String
        let url: String
        let path: String
        let headers: String
        let body: String?

        init(_ request: URLRequest) {
            method = request.httpMethod ?? "GET"
            url = request.url?.absoluteString ?? ""
            path = request.url?.path ?? "/"
            headers = DevAPITestExchange.headersText(request.allHTTPHeaderFields ?? [:])
            body = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        }
    }

    static func headersText(_ fields: [AnyHashable: Any]) -> String {
        fields.map { field in
            let name = String(describing: field.key)
            let value = DebugActivity.isSensitiveKey(name) ? "[redacted]" : String(describing: field.value)
            return "\(name): \(value)"
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .joined(separator: "\n")
    }
}

struct DevAPITestResponse {
    let status: Int
    let retryAfter: String?
    let headers: String
    let rawBody: String
    let body: String

    init(http: HTTPURLResponse, data: Data) {
        status = http.statusCode
        retryAfter = http.value(forHTTPHeaderField: "Retry-After")
        headers = DevAPITestExchange.headersText(http.allHeaderFields)
        rawBody = String(decoding: data, as: UTF8.self)
        if let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed),
           let pretty = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) {
            body = String(decoding: pretty, as: UTF8.self)
        } else {
            body = rawBody
        }
    }
}
extension DebugActivity {
    func record(_ exchange: DevAPITestExchange, session: UUID) {
        guard session == self.session else { return }
        let request = exchange.request
        let response = exchange.response
        let responseStatus = response.map { "HTTP \($0.status)" } ?? "No HTTP response"
        let payload = [
            "Total response time: \(exchange.elapsedMilliseconds) ms",
            "Request: \(request.method) \(request.url)",
            request.headers,
            request.body ?? "",
            "Response: \(responseStatus)",
            response?.headers ?? "",
            response?.rawBody ?? ""
        ].joined(separator: "\n\n")
        recordHTTPExchange("\(request.method) \(request.path)", status: response?.status, payload: payload, session: session,
                           sections: [
                               DeveloperTextSection(title: "Request", text: exchange.requestText),
                               DeveloperTextSection(title: "Response", text: exchange.responseText)
                           ])
    }
}
#endif
