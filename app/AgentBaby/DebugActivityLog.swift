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

    nonisolated static let maximumBytes = 32_768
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

    struct LimitedPayload {
        static let omission = "{\n  \"omitted\": \"Payload exceeds 32 KiB or diagnostic structure limits\"\n}"
        private static let sensitive = ["token", "password", "authorization", "cookie", "secret", "credential",
                                        "signature", "signedurl", "privatekey"]
        private var remainingNodes = 512
        private var remainingBytes: Int

        init(bytes: Int) { remainingBytes = bytes }

        mutating func sanitize(_ value: Any, depth: Int = 0) throws -> Any {
            guard depth <= 10, remainingNodes > 0 else { throw Oversized() }
            remainingNodes -= 1
            if let object = value as? [String: Any] {
                guard object.count <= remainingNodes else { throw Oversized() }
                var result: [String: Any] = [:]
                for (key, field) in object {
                    try consume(key)
                    let sensitive = DebugActivity.isSensitiveKey(key)
                    result[key] = sensitive ? "[redacted]" : try sanitize(field, depth: depth + 1)
                }
                return result
            }
            if let array = value as? [Any] {
                guard array.count <= remainingNodes else { throw Oversized() }
                return try array.map { try sanitize($0, depth: depth + 1) }
            }
            if let url = value as? URL {
                try consume(url.absoluteString)
                return DebugActivity.safeURL(url)
            }
            if let string = value as? String {
                try consume(string)
                if let url = URLComponents(string: string), url.host != nil {
                    return DebugActivity.safeURL(url)
                }
            }
            return value
        }

        private mutating func consume(_ value: String) throws {
            let bytes = value.utf8.prefix(remainingBytes + 1).count
            guard bytes <= remainingBytes else { throw Oversized() }
            remainingBytes -= bytes
        }
    }

    private struct Oversized: Error {}

    nonisolated static func pretty(_ value: Any, maximumBytes: Int = maximumBytes) -> String {
        var payload = LimitedPayload(bytes: maximumBytes)
        do {
            let sanitized = try payload.sanitize(value)
            let data = try JSONSerialization.data(withJSONObject: sanitized, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
            if data.count > maximumBytes { return LimitedPayload.omission }
            return String(decoding: data, as: UTF8.self)
        } catch is Oversized {
            return LimitedPayload.omission
        } catch {
            return "Payload unavailable."
        }
    }

    nonisolated private static func safeURL(_ url: URL?) -> String {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "" }
        return safeURL(components)
    }

    nonisolated private static func safeURL(_ url: URLComponents) -> String {
        var components = url
        components.user = nil
        components.password = nil
        components.fragment = nil
        let allowed = components.queryItems?.filter { item in
            guard let value = item.value, value.utf8.prefix(6).count <= 5 else { return false }
            let bytes = Array(value.utf8)
            switch item.name {
            case "region": return bytes.count == 2 && bytes.allSatisfy { (65...90).contains($0) }
            case "locale":
                let pieces = value.split(separator: "-", omittingEmptySubsequences: false)
                return (1...2).contains(pieces.count)
                    && pieces[0].utf8.count == 2 && pieces[0].utf8.allSatisfy { (97...122).contains($0) }
                    && (pieces.count == 1 || (pieces[1].utf8.count == 2 && pieces[1].utf8.allSatisfy { (65...90).contains($0) }))
            default: return false
            }
        }
        components.queryItems = allowed?.isEmpty == false ? allowed : nil
        return components.string ?? ""
    }

    nonisolated static func payload(_ data: Data?, redactAccount: Bool = false) -> Any {
        guard !redactAccount else { return "[redacted account payload]" }
        guard let data, !data.isEmpty else { return NSNull() }
        guard data.count <= maximumBytes else { return ["omitted": "Payload exceeds 32 KiB", "bytes": data.count] as [String: Any] }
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
                "elapsed": start.duration(to: .now).description, "errorClass": HealthDiagnostics.Failure.classify(error).kind.rawValue, "errorCode": failure.code
            ], session: logSession)
            throw error
        }
    }
}

#endif
