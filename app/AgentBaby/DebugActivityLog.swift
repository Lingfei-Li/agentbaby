#if DEBUG
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation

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
    }

    static let shared = DebugActivity()
    private(set) var entries: [Entry] = []
    @ObservationIgnored private var session = UUID()

    func record(_ category: Category, _ title: String, level: Level = .info, _ fields: [String: Any]) {
        entries.insert(Entry(category: category, level: level, title: title,
                             payload: Self.pretty(fields, maximumBytes: 32_768)), at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    private func recordRequest(_ title: String, level: Level, _ fields: [String: Any], session: UUID) {
        guard session == self.session else { return }
        record(.api, title, level: level, fields)
    }

    func clear() {
        session = UUID()
        entries.removeAll()
    }

    private static func sanitize(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.reduce(into: [String: Any]()) { result, field in
                let key = field.key.lowercased()
                let sensitive = ["token", "password", "authorization", "cookie", "secret", "credential", "signature", "signedurl", "privatekey"]
                result[field.key] = sensitive.contains(where: { key.contains($0) }) ? "[redacted]" : sanitize(field.value)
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

    nonisolated static func send(_ request: URLRequest, using session: URLSession, accountAction: String? = nil) async throws -> (Data, URLResponse) {
        let logSession = await shared.session
        let start = ContinuousClock.now
        let title = accountAction ?? "\(request.httpMethod ?? "GET") \(request.url?.path ?? "/")"
        func payload(_ data: Data?) -> Any {
            guard accountAction == nil else { return "[redacted account payload]" }
            guard let data, !data.isEmpty else { return NSNull() }
            return (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) ?? ["bytes": data.count]
        }
        let url = safeURL(request.url)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let level: Level = switch status {
            case 200..<300: .info
            case 300..<400, 429: .warning
            default: .error
            }
            await shared.recordRequest(title, level: level, [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody),
                "status": status, "elapsed": start.duration(to: .now).description, "response": payload(data)
            ], session: logSession)
            return (data, response)
        } catch {
            let failure = error as NSError
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            await shared.recordRequest(title, level: cancelled ? .warning : .error, [
                "url": url, "method": request.httpMethod ?? "GET", "request": payload(request.httpBody),
                "elapsed": start.duration(to: .now).description, "errorDomain": failure.domain, "errorCode": failure.code
            ], session: logSession)
            throw error
        }
    }
}

#endif
