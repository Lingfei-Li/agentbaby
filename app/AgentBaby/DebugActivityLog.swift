#if DEBUG
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation

struct DeveloperTextSection {
    let title: String
    let text: String

    static func document(_ sections: [Self]) -> String {
        sections.map { "\($0.title)\n\($0.text)" }.joined(separator: "\n\n")
    }

    static func jsonSections(in text: String) -> [Self] {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [] }
        return json.keys.sorted().compactMap { key in
            guard let value = json[key] else { return nil }
            if let string = value as? String { return Self(title: key, text: string) }
            guard let data = try? JSONSerialization.data(withJSONObject: value,
                                                        options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
            return Self(title: key, text: String(decoding: data, as: UTF8.self))
        }
    }
}

@MainActor @Observable
final class DebugActivity {
    enum Category: String, CaseIterable {
        case api = "API"
        case database = "Database"
        case storage = "Storage"
        case llm = "LLM"
    }

    enum Level: String, CaseIterable {
        case info = "Info"
        case warning = "Warning"
        case error = "Error"
    }

    struct Entry: Identifiable {
        let id = UUID()
        let date = Date()
        let category: Category
        let level: Level
        let title: String
        let payload: String
        let sections: [DeveloperTextSection]?
    }

    static let shared = DebugActivity()
    private(set) var entries: [Entry] = []
    @ObservationIgnored private(set) var session = UUID()

    func record(_ category: Category, _ title: String, level: Level = .info, _ fields: [String: Any]) {
        append(category, title, level: level, payload: Self.pretty(fields, maximumBytes: 32_768))
    }

    private func append(_ category: Category, _ title: String, level: Level, payload: String,
                        sections: [DeveloperTextSection]? = nil) {
        entries.insert(Entry(category: category, level: level, title: title, payload: payload, sections: sections), at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    private func recordRequest(_ title: String, level: Level, _ fields: [String: Any], session: UUID) {
        guard session == self.session else { return }
        record(.api, title, level: level, fields)
    }

    func recordHTTPExchange(_ title: String, status: Int?, payload: String, session: UUID,
                            sections: [DeveloperTextSection]? = nil) {
        guard session == self.session else { return }
        append(.api, title, level: Self.httpLevel(status), payload: payload, sections: sections)
    }

    nonisolated private static func httpLevel(_ status: Int?) -> Level {
        switch status ?? 0 {
        case 200..<300: .info
        case 300..<400, 429: .warning
        default: .error
        }
    }

    func clear() {
        session = UUID()
        entries.removeAll()
    }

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
           url.host != nil { return safeURL(url.url) }
        return value
    }

    static func pretty(_ value: Any, maximumBytes: Int? = nil) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: sanitize(value), options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) else {
            return "Payload unavailable."
        }
        if let maximumBytes, data.count > maximumBytes { return "{\n  \"omitted\": \"Payload exceeds 32 KiB\",\n  \"bytes\": \(data.count)\n}" }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated private static func safeURL(_ url: URL?) -> String {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "" }
        components.user = nil
        components.password = nil
        components.fragment = nil
        components.queryItems = components.queryItems?.filter { ["region", "locale"].contains($0.name) }
        if components.queryItems?.isEmpty == true { components.queryItems = nil }
        return components.string ?? ""
    }

    nonisolated private static func payload(_ data: Data?, redactAccount: Bool) -> Any {
        guard !redactAccount else { return "[redacted account payload]" }
        guard let data, !data.isEmpty else { return NSNull() }
        return (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) ?? ["bytes": data.count]
    }

    nonisolated static func send(_ request: URLRequest, using session: URLSession, accountAction: String? = nil) async throws -> (Data, URLResponse) {
        let logSession = await shared.session
        let start = ContinuousClock.now
        let title = accountAction ?? "\(request.httpMethod ?? "GET") \(request.url?.path ?? "/")"
        let redactAccount = accountAction != nil
        let url = safeURL(request.url)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            await shared.recordRequest(title, level: httpLevel(status), [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody, redactAccount: redactAccount),
                "status": status, "elapsed": start.duration(to: .now).description, "response": payload(data, redactAccount: redactAccount)
            ], session: logSession)
            return (data, response)
        } catch {
            let failure = error as NSError
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            await shared.recordRequest(title, level: cancelled ? .warning : .error, [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody, redactAccount: redactAccount),
                "elapsed": start.duration(to: .now).description, "errorDomain": failure.domain, "errorCode": failure.code
            ], session: logSession)
            throw error
        }
    }
}

#endif
