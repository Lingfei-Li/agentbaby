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
    nonisolated static let maximumBytes = 32_768
    private(set) var entries: [Entry] = []
    private var generation = UUID()

    func record(_ category: String, _ title: String, _ fields: [String: Any]) {
        entries.insert(Entry(category: category, title: title, payload: Self.pretty(fields, maximumBytes: Self.maximumBytes)), at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    func clear() {
        generation = UUID()
        entries.removeAll()
    }

    private func recordHTTP(_ title: String, _ fields: [String: Any], from generation: UUID) {
        guard self.generation == generation else { return }
        record("API", title, fields)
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
                    let sensitive = Self.sensitive.contains { key.lowercased().contains($0) }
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

    nonisolated static func payload(_ data: Data?) -> Any {
        guard let data, !data.isEmpty else { return NSNull() }
        guard data.count <= maximumBytes else { return ["omitted": "Payload exceeds 32 KiB", "bytes": data.count] as [String: Any] }
        return (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) ?? ["bytes": data.count]
    }

    nonisolated static func send(_ request: URLRequest, using session: URLSession, accountAction: String? = nil) async throws -> (Data, URLResponse) {
        let generation = await shared.generation
        let start = ContinuousClock.now
        let title = accountAction ?? "\(request.httpMethod ?? "GET") \(request.url?.path ?? "/")"
        func loggedPayload(_ data: Data?) -> Any {
            accountAction != nil ? "[redacted account payload]" : payload(data)
        }
        let url = safeURL(request.url)
        do {
            let (data, response) = try await session.data(for: request)
            await shared.recordHTTP(title, [
                "url": url, "method": request.httpMethod ?? "GET", "request": loggedPayload(request.httpBody),
                "status": (response as? HTTPURLResponse)?.statusCode ?? 0,
                "elapsed": start.duration(to: .now).description, "response": loggedPayload(data)
            ], from: generation)
            return (data, response)
        } catch {
            await shared.recordHTTP(title, [
                "url": url, "method": request.httpMethod ?? "GET", "request": loggedPayload(request.httpBody),
                "elapsed": start.duration(to: .now).description, "error": HealthDiagnostics.Failure.classify(error).label
            ], from: generation)
            throw error
        }
    }
}

#endif
