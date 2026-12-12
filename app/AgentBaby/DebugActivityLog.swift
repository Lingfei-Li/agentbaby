#if DEBUG
import Foundation
import Observation

@MainActor @Observable
final class DebugActivity {
    struct Entry: Identifiable {
        let id = UUID()
        let date = Date()
        let category: String
        let title: String
        let payload: String
    }

    static let shared = DebugActivity()
    private(set) var entries: [Entry] = []

    func record(_ category: String, _ title: String, _ fields: [String: Any]) {
        append(category, title, payload: Self.pretty(fields, maximumBytes: 32_768))
    }

    func record(_ exchange: DevAPITestExchange) {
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
        append("API", "\(request.method) \(request.path)", payload: payload)
    }

    private func append(_ category: String, _ title: String, payload: String) {
        entries.insert(Entry(category: category, title: title, payload: payload), at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    func clear() { entries.removeAll() }

    nonisolated static func isSensitiveKey(_ key: String) -> Bool {
        let key = key.lowercased()
        let sensitive = ["token", "password", "authorization", "cookie", "secret", "credential",
                         "signature", "signedurl", "privatekey", "api-key"]
        return sensitive.contains { key.contains($0) }
    }

    private static func sanitize(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.reduce(into: [String: Any]()) { result, field in
                result[field.key] = isSensitiveKey(field.key) ? "[redacted]" : sanitize(field.value)
            }
        }
        if let array = value as? [Any] { return array.map(sanitize) }
        if let string = value as? String, let url = URLComponents(string: string),
           url.host != nil, url.query != nil { return safeURL(url.url) }
        return value
    }

    static func pretty(_ value: Any, maximumBytes: Int? = nil) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: sanitize(value), options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) else {
            return "Payload unavailable."
        }
        if let maximumBytes, data.count > maximumBytes { return "{\n  \"omitted\": \"Payload exceeds 32 KiB\",\n  \"bytes\": \(data.count)\n}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func safeURL(_ url: URL?) -> String {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "" }
        components.user = nil
        components.password = nil
        components.fragment = nil
        components.queryItems = components.queryItems?.filter { ["region", "locale"].contains($0.name) }
        if components.queryItems?.isEmpty == true { components.queryItems = nil }
        return components.string ?? ""
    }

    nonisolated static func send(_ request: URLRequest, using session: URLSession, accountAction: String? = nil) async throws -> (Data, URLResponse) {
        let start = ContinuousClock.now
        let title = accountAction ?? "\(request.httpMethod ?? "GET") \(request.url?.path ?? "/")"
        func payload(_ data: Data?) -> Any {
            guard accountAction == nil else { return "[redacted account payload]" }
            guard let data, !data.isEmpty else { return NSNull() }
            return (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) ?? ["bytes": data.count]
        }
        let url = await safeURL(request.url)
        do {
            let (data, response) = try await session.data(for: request)
            await shared.record("API", title, [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody),
                "status": (response as? HTTPURLResponse)?.statusCode ?? 0,
                "elapsed": start.duration(to: .now).description, "response": payload(data)
            ])
            return (data, response)
        } catch {
            let failure = error as NSError
            await shared.record("API", title, [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody),
                "elapsed": start.duration(to: .now).description, "errorDomain": failure.domain, "errorCode": failure.code
            ])
            throw error
        }
    }
}

#endif
