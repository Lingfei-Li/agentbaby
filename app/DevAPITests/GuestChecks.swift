import CryptoKit
import Foundation

extension ContractChecks {
    private final class GuestFixture: GuestAppAttest, GuestAttestKeyStore {
        var key: GuestAttestKey?
        var generated = 0
        var proofs: [(id: String, hash: Data, kind: GuestProofKind)] = []
        let proofBytes = Data([0xfb, 0xff])
        var time = Date()

        func generateKey() async throws -> String {
            generated += 1
            return Data(repeating: UInt8(generated), count: 32).base64EncodedString()
        }

        func proof(for keyID: String, challengeHash: Data, kind: GuestProofKind) async throws -> Data {
            proofs.append((keyID, challengeHash, kind))
            return proofBytes
        }

        func isInvalidKey(_ error: Error) -> Bool { false }

        func load() throws -> GuestAttestKey? { key }
        func save(_ key: GuestAttestKey) throws { self.key = key }
        func clear() throws { key = nil }

        func session(_ api: DevPipAPI) -> GuestPipSession {
            GuestPipSession(api: api, attest: self, keys: self, now: { self.time }, backoff: {})
        }
    }

    private static func verifyGuestRequest(_ request: URLRequest, challenge: String?,
                                           fixture: GuestFixture) throws {
        try check(request.httpMethod == "POST" && request.url?.query == nil, "guest method and query")
        try check(request.value(forHTTPHeaderField: "Authorization") == nil, "guest bootstrap includes auth")
        if let challenge {
            let proof = try JSONDecoder().decode([String: String].self, from: request.httpBody ?? Data())
            let recorded = try fixture.proofs.last.unwrap()
            try check(recorded.hash == Data(SHA256.hash(data: Data(challenge.utf8))), "challenge must hash ASCII")
            try check(proof == ["challenge": challenge, "keyId": recorded.id, "proofType": recorded.kind.rawValue,
                                "proof": "+/8="], "guest proof wire format")
            try check(request.value(forHTTPHeaderField: "Content-Type") == "application/json", "guest proof content type")
        } else {
            try check(request.httpBody == nil && request.value(forHTTPHeaderField: "Content-Type") == nil, "guest challenge body")
        }
    }

    static func checkGuestIdentity() async throws {
        let fixture = GuestFixture()
        let turn = try SyntheticPipTurn()
        var requests = 0
        var exchanges = 0
        var issuedChallenge = ""
        var inputs: [Data] = []
        var tokens: [String] = []
        let api = DevPipAPI { request in
            switch request.url?.path {
            case "/v1/guest/challenges":
                requests += 1
                try verifyGuestRequest(request, challenge: nil, fixture: fixture)
                issuedChallenge = String(repeating: requests.isMultiple(of: 2) ? "_" : "-", count: 43)
                return try response(request, 201, ["challenge": issuedChallenge, "expiresInSeconds": 120])
            case "/v1/guest/sessions":
                try verifyGuestRequest(request, challenge: issuedChallenge, fixture: fixture)
                exchanges += 1
                return try response(request, 201, ["accessToken": "guest-\(exchanges)", "tokenType": "Bearer", "expiresInSeconds": 600])
            case "/v1/agent/turns":
                inputs.append(try request.httpBody.unwrap())
                tokens.append(try request.value(forHTTPHeaderField: "Authorization").unwrap())
                if tokens.count == 1 { return try response(request, 401, ["message": "Unauthorized"]) }
                if tokens.count == 4 {
                    return try response(request, 403, ["turnId": turn.id, "error": ["code": "input_rejected"]])
                }
                return try response(request, 200, ["turnId": turn.id, "output": "Fixture response"])
            default:
                throw Failed(reason: "unexpected guest route")
            }
        }

        let first = fixture.session(api)
        _ = try await first.run(turn)
        try check(tokens == ["Bearer guest-1", "Bearer guest-2"], "expired credential must renew once")
        try check(inputs == [turn.body, turn.body], "renewal changed turn bytes")
        try check(fixture.key?.state == .registered && fixture.generated == 1, "registration state")
        _ = try await first.run(turn)
        try check(exchanges == 2 && tokens.last == "Bearer guest-2", "valid guest token reused")
        do {
            _ = try await first.run(turn)
            throw Failed(reason: "input rejection was ignored")
        } catch DevPipError.service(403, "input_rejected", _) {}
        try check(exchanges == 2, "screened input must not renew")

        let relaunched = fixture.session(api)
        _ = try await relaunched.run(turn)
        try check(exchanges == 3 && fixture.generated == 1, "relaunch must assert the same key")
        fixture.time.addTimeInterval(576)
        _ = try await relaunched.run(turn)
        try check(exchanges == 4 && fixture.proofs.map(\.kind) == [.attestation, .assertion, .assertion, .assertion],
                  "renew before expiry and assert without generating a new key")

        try await checkGuestRegistrationRecovery()
        try await checkGuestFailurePaths()
        print("Passed guest registration, encoding, renewal, replay, relaunch, recovery, cancellation and throttling checks.")
    }

    private static func checkGuestRegistrationRecovery() async throws {
        let fixture = GuestFixture()
        var exchanges = 0
        let turn = try SyntheticPipTurn()
        let api = DevPipAPI { request in
            switch request.url?.path {
            case "/v1/guest/challenges":
                return try response(request, 201, ["challenge": String(repeating: "a", count: 43), "expiresInSeconds": 120])
            case "/v1/guest/sessions":
                exchanges += 1
                switch exchanges {
                case 1:
                    try check(fixture.key?.state == .pending, "persist candidate before first exchange")
                    throw URLError(.networkConnectionLost)
                case 2:
                    try check(fixture.generated == 1, "lost exchange must try an assertion first")
                    return try response(request, 409, ["error": ["code": "key_not_registered"]])
                default:
                    return try response(request, 201, ["accessToken": "recovered", "tokenType": "Bearer", "expiresInSeconds": 600])
                }
            case "/v1/agent/turns":
                return try response(request, 200, ["turnId": turn.id, "output": "Recovered"])
            default:
                throw Failed(reason: "unexpected recovery route")
            }
        }
        _ = try await fixture.session(api).run(turn)
        try check(fixture.generated == 2 && fixture.proofs.map(\.kind) == [.attestation, .assertion, .attestation],
                  "replace an unregistered candidate")
    }

    private static func checkGuestFailurePaths() async throws {
        let turn = try SyntheticPipTurn()
        var requests = 0
        let throttled = DevPipAPI { request in
            requests += 1
            try check(request.url?.path == "/v1/guest/challenges", "throttled challenge must stop before proof")
            return try response(request, 429, ["error": ["code": "rate_limited"]], headers: ["Retry-After": "5"])
        }
        do {
            _ = try await GuestFixture().session(throttled).run(turn)
            throw Failed(reason: "guest throttle was ignored")
        } catch DevPipError.service(429, "rate_limited", 5) {}
        try check(requests == 1, "guest throttle with Retry-After must not auto-retry")

        let canceled = DevPipAPI { request in
            try check(request.url?.path == "/v1/guest/challenges", "cancellation must stop before proof")
            withUnsafeCurrentTask { $0?.cancel() }
            return try response(request, 201, ["challenge": String(repeating: "z", count: 43), "expiresInSeconds": 120])
        }
        let fixture = GuestFixture()
        do {
            _ = try await fixture.session(canceled).run(turn)
            throw Failed(reason: "canceled guest exchange completed")
        } catch is CancellationError {}
        try check(fixture.proofs.isEmpty, "proof created after cancellation")
    }

}

private extension Optional {
    func unwrap() throws -> Wrapped {
        guard let self else { throw ContractChecks.Failed(reason: "missing expected fixture value") }
        return self
    }
}
