import Foundation
import CryptoKit

// Build with swiftc -DDEBUG app/AgentBaby/{DevPipAPI,DevAPITestRequest,GuestPipSession,DebugActivityLog,HealthDiagnostics}.swift app/DevAPITests/{ContractChecks,GuestChecks}.swift -o /tmp/dev-api-checks
@main
struct ContractChecks {
    struct Failed: Error { let reason: String }
    static func check(_ condition: Bool, _ reason: String) throws {
        if !condition { throw Failed(reason: reason) }
    }

    static func response(_ request: URLRequest, _ status: Int, _ json: [String: Any],
                         headers: [String: String] = [:]) throws -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: headers)!
        return (try JSONSerialization.data(withJSONObject: json), response)
    }

    static func checkManualRequests() async throws {
        let base = URL(string: "https://fixture.invalid")!
        let manifest = try DevAPITestRequest.manifest(region: " US ", locale: "en-US").urlRequest(base: base, token: "test")
        try check(manifest.url?.query == "region=US&locale=en-US" && manifest.value(forHTTPHeaderField: "Authorization") == nil,
                  "manifest parameters and public auth")
        let profile = try DevAPITestRequest.profile.urlRequest(base: base, token: "test")
        try check(profile.httpMethod == "GET" && profile.url?.path == "/v1/users/me" &&
                  profile.value(forHTTPHeaderField: "Authorization") == "Bearer test", "profile request")
        let help = try DevAPITestRequest.guide(.draft).urlRequest(base: base, token: "test")
        let helpBody = try JSONSerialization.jsonObject(with: help.httpBody!) as? [String: Any]
        try check(helpBody?["schemaVersion"] as? Int == 1 && helpBody?["topic"] as? String == "draft_confirmation", "guide parameters")

        let prompt = "Explain \"white light\".\nUse a prism."
        let plain = try DevAPITestRequest.turn(id: "plain", input: prompt, model: .serverDefault).urlRequest(base: base, token: "test")
        let plainBody = try JSONSerialization.jsonObject(with: plain.httpBody!) as? [String: String]
        try check(plainBody?["input"] == prompt, "encode ordinary text and preserve quotes and newlines")
        do {
            _ = try DevAPITestRequest.turn(id: "blank", input: " \n", model: .serverDefault).urlRequest(base: base, token: "test")
            throw Failed(reason: "accepted an empty input")
        } catch DevAPITestRequest.Validation.input {}

        let input = #"{"question":"What is a prism?","token":"fixture-value"}"#
        let turn = DevAPITestRequest.turn(id: "manual-1", input: input, model: .serverDefault)
        let expected = try turn.urlRequest(base: base, token: "test").httpBody
        let kimi = try DevAPITestRequest.turn(id: "manual-2", input: input, model: .kimi).urlRequest(base: base, token: "test")
        let kimiBody = try JSONSerialization.jsonObject(with: kimi.httpBody!) as? [String: Any]
        try check(kimiBody?["model"] as? String == "kimi_k3.1_pro", "optional model uses the gateway selector")
        var count = 0
        let api = DevPipAPI { request in
            count += 1
            try check(request.httpBody == expected && request.httpMethod == "POST", "manual replay preserves exact bytes")
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any]
            try check(body?["model"] == nil && body?["input"] is [String: String], "omit the default model and preserve JSON input")
            try await Task.sleep(for: .milliseconds(18))
            return try response(request, count == 1 ? 202 : 409,
                                ["turnId": "manual-1", "token": "synthetic-output"],
                                headers: ["Retry-After": "1", "Set-Cookie": "fixture-cookie"])
        }
        let pending = try await api.invoke(turn, token: "test")
        try check(count == 1 && pending.response?.status == 202 && pending.response?.retryAfter == "1",
                  "return the pending result without polling")
        try check(pending.elapsedMilliseconds >= 18 && pending.request.body == expected.map { String(decoding: $0, as: UTF8.self) },
                  "record elapsed time and exact request bytes")
        try check(pending.request.headers.contains("Authorization: [redacted]") &&
                  pending.response?.headers.localizedCaseInsensitiveContains("Set-Cookie: [redacted]") == true,
                  "mask credential headers in both directions")
        try await MainActor.run {
            let log = DebugActivity()
            let originalSession = log.session
            log.clear()
            log.record(pending, session: originalSession)
            try check(log.entries.isEmpty, "in-flight manual exchange repopulated cleared log")
            log.record(pending, session: log.session)
            let entry = log.entries.first
            try check(entry?.category == .api && entry?.level == .info, "classify a pending manual response")
            try check(entry?.payload.contains("fixture-value") == true && entry?.payload.contains("synthetic-output") == true &&
                      entry?.payload.contains("fixture-cookie") == false, "keep raw payloads and mask credentials in the activity log")
            let sections = entry?.sections ?? []
            try check(sections.map(\.title) == ["Request", "Response"], "keep request and response copy sections")
            try check(sections[0].text.hasSuffix(pending.request.body ?? "") &&
                      sections[1].text.hasSuffix(pending.response?.rawBody ?? "") &&
                      !DeveloperTextSection.document(sections).contains("fixture-cookie"), "copy raw bodies with masked headers")
        }
        let conflict = try await api.invoke(turn, token: "test")
        try check(count == 2 && conflict.response?.status == 409 && conflict.response?.body.contains("manual-1") == true,
                  "show non-success JSON")
        let offline = DevPipAPI { _ in throw URLError(.notConnectedToInternet) }
        let failed = try await offline.invoke(.health)
        try check(failed.response == nil && failed.request.path == "/health", "keep request diagnostics on transport failure")
        do {
            _ = try await api.invoke(turn)
            throw Failed(reason: "sent a protected manual request without a token")
        } catch DevPipError.missingToken { try check(count == 2, "missing token reached the transport") }
    }

    static func checkSelectedModelTurns() async throws {
        for (model, selector) in [(DevAPITestRequest.Model.kimi, "kimi_k3.1_pro"),
                                  (.deepSeek, "api_deepseek_v4.1_flash")] {
            let turn = try SyntheticPipTurn(model: model)
            let api = DevPipAPI { request in
                let body = try JSONDecoder().decode([String: String].self, from: request.httpBody!)
                try check(body == ["turnId": turn.id, "input": SyntheticPipTurn.fixture, "model": selector],
                          "send the synthetic fixture with the selected API model")
                return try response(request, 200, ["turnId": turn.id, "output": "Test response"])
            }
            guard case .completed("Test response") = try await api.run(turn, token: "test") else {
                throw Failed(reason: "selected model turn did not complete")
            }
        }
    }

    static func main() async throws {
        try await checkManualRequests()
        let turn = try SyntheticPipTurn()
        var count = 0
        let api = DevPipAPI { request in
            try check(request.url?.path == "/v1/agent/turns" && request.url?.query == nil, "turn route")
            try check(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Content-Type") == "application/json", "JSON POST")
            try check(request.value(forHTTPHeaderField: "Authorization") == "Bearer test", "turn auth")
            try check(request.httpBody == turn.body, "retry bytes changed")
            let body = try JSONDecoder().decode([String: String].self, from: turn.body)
            try check(body == ["turnId": turn.id, "input": "Explain how a prism separates white light."], "unexpected input")
            count += 1
            if count == 1 { return try response(request, 202, ["turnId": turn.id], headers: ["Retry-After": "1"]) }
            return try response(request, 200, ["turnId": turn.id, "output": "A synthetic answer."])
        }
        if case let .completed(text) = try await api.run(turn, token: "test") {
            try check(count == 2 && text == "A synthetic answer.", "pending replay")
        } else { throw Failed(reason: "expected completion") }
        let observed = HealthDiagnostics.snapshot()
        guard let firstAttempt = observed.first(where: { $0.stage == .attempt }) else { throw Failed(reason: "missing attempt chain") }
        let events = observed.filter { $0.id == firstAttempt.id }
        try check(events.filter { $0.stage == .attempt }.compactMap(\.attempt) == [1, 2], "attempt correlation")
        try check(events.contains { $0.stage == .retry && $0.outcome == .success && $0.value == 1_000 },
                  "retry delay missing")
        try await checkSelectedModelTurns()
        do {
            _ = try await api.run(turn, token: "")
            throw Failed(reason: "missing token accepted")
        } catch DevPipError.missingToken { try check(count == 2, "sent without token") }

        for status in [200, 202] {
            let mismatched = DevPipAPI { try response($0, status, ["turnId": "other", "output": "stale"]) }
            do {
                _ = try await mismatched.run(turn, token: "test")
                throw Failed(reason: "accepted wrong turn")
            } catch DevPipError.invalidResponse {}
        }
        for status in [401, 403, 409, 429, 502, 503, 504] {
            let code = "model_unavailable"
            let isGateway = [401, 429].contains(status)
            let denied = DevPipAPI {
                try response($0, status, isGateway ? ["message": "Gateway error"] : ["turnId": turn.id, "error": ["code": code]],
                             headers: ["Retry-After": "2"])
            }
            do {
                _ = try await denied.run(turn, token: "test")
                throw Failed(reason: "accepted error response")
            } catch let DevPipError.service(received, detail, delay) {
                try check(received == status && delay == 2 && detail == (isGateway ? nil : code), "error envelope")
            }
        }
        let late = DevPipAPI { request in
            withUnsafeCurrentTask { $0?.cancel() }
            return try response(request, 200, ["turnId": turn.id, "output": "stale"])
        }
        let canceled = Task { try await late.run(turn, token: "test") }
        do {
            _ = try await canceled.value
            throw Failed(reason: "delivered canceled result")
        } catch is CancellationError {}
        try check(HealthDiagnostics.snapshot().contains { $0.stage == .attempt && $0.outcome == .cancelled },
                  "attempt cancellation missing")

        for tampered in [false, true] {
            let bytes = Data("synthetic".utf8)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let content = DevPipAPI { request in
                try check(request.value(forHTTPHeaderField: "Authorization") == nil, "public request included auth")
                if request.url?.path == "/v1/content/manifest" {
                    try check(request.url?.query == "region=US&locale=en-US", "content routing")
                    return try response(request, 200, ["schemaVersion": 1, "status": "synthetic", "locale": "en-US", "region": "US",
                        "bundle": ["schemaVersion": 1, "sha256": digest, "url": "https://fixture.invalid/sample?versionId=one", "expiresInSeconds": 300]])
                }
                try check(request.url?.host == "fixture.invalid", "bundle URL")
                return (tampered ? Data() : bytes, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            do { try await content.verifyManifest(); try check(!tampered, "accepted corrupted bundle") }
            catch DevPipError.invalidResponse { try check(tampered, "rejected valid bundle") }
        }
        print("Passed manual requests, fixture, replay, error, cancellation, manifest and digest checks.")
        try await checkGuestIdentity()

        if CommandLine.arguments.contains("--live") {
            let live = DevPipAPI()
            try await live.checkHealth()
            print("Live public health passed.")
            try await live.verifyManifest()
            print("Live public manifest and signed bundle digest passed.")
            if let token = ProcessInfo.processInfo.environment["AGENTBABY_DEV_ACCESS_TOKEN"], !token.isEmpty {
                guard case .completed = try await live.run(turn, token: token) else { throw Failed(reason: "live turn remains pending") }
                print("Live authenticated synthetic turn passed.")
            } else { print("Authenticated live turn skipped. No dev access token supplied.") }
        }
    }
}
