#if DEBUG
import CryptoKit
import Foundation

protocol GuestAppAttest {
    func generateKey() async throws -> String
    func proof(for keyID: String, challengeHash: Data, kind: GuestProofKind) async throws -> Data
    func isInvalidKey(_ error: Error) -> Bool
}

enum GuestProofKind: String, Codable {
    case attestation, assertion
}

struct GuestAttestKey: Codable {
    enum State: String, Codable { case generated, pending, registered }

    let id: String
    var state: State
}

protocol GuestAttestKeyStore {
    func load() throws -> GuestAttestKey?
    func save(_ key: GuestAttestKey) throws
    func clear() throws
}

struct GuestAccessToken {
    let value: String
    let expiresAt: Date
}

actor GuestPipSession {
    private let api: DevPipAPI
    private let attest: any GuestAppAttest
    private let keys: any GuestAttestKeyStore
    private let now: () -> Date
    private let backoff: () async throws -> Void
    private var current: GuestAccessToken?
    private var renewal: Task<GuestAccessToken, Error>?

    init(api: DevPipAPI = DevPipAPI(), attest: any GuestAppAttest, keys: any GuestAttestKeyStore,
         now: @escaping () -> Date = Date.init,
         backoff: @escaping () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }) {
        self.api = api
        self.attest = attest
        self.keys = keys
        self.now = now
        self.backoff = backoff
    }

    func run(_ turn: SyntheticPipTurn) async throws -> DevPipAPI.Result {
        guard now() < turn.expiresAt else { throw DevPipError.expired }
        let token = try await accessToken()
        do {
            return try await api.run(turn, token: token)
        } catch let DevPipError.service(status, code, _) where
            (status == 401 || status == 403) && (code == nil || code == "authentication_required") {
            let renewed = try await accessToken(replacing: token)
            return try await api.run(turn, token: renewed)
        }
    }

    private func accessToken(replacing rejected: String? = nil) async throws -> String {
        try Task.checkCancellation()
        if let current, current.value != rejected, current.expiresAt.timeIntervalSince(now()) > 30 {
            return current.value
        }
        if let rejected, current?.value == rejected { current = nil }

        let task: Task<GuestAccessToken, Error>
        let startsRenewal = renewal == nil
        if let renewal {
            task = renewal
        } else {
            task = Task { try await establish() }
            renewal = task
        }
        defer { if startsRenewal { renewal = nil } }
        let token = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        if startsRenewal { current = token }
        try Task.checkCancellation()
        return token.value
    }

    private func establish() async throws -> GuestAccessToken {
        var retriedTemporaryFailure = false
        for attempt in 0..<4 {
            try Task.checkCancellation()
            do {
                return try await exchange()
            } catch {
                try Task.checkCancellation()
                guard attempt < 3 else { throw error }
                if attest.isInvalidKey(error) {
                    try keys.clear()
                } else if case DevPipError.service(let status, let code, let retryAfter) = error {
                    if status == 409 && code == "key_not_registered" {
                        try keys.clear()
                    } else if status == 409 && code == "key_already_registered" {
                        guard var key = try keys.load() else { throw error }
                        key.state = .registered
                        try keys.save(key)
                    } else if (status == 401 && code == "invalid_proof") ||
                                (status == 409 && code == "challenge_unavailable") {
                        continue
                    } else if !retriedTemporaryFailure && (status == 503 || (status == 429 && retryAfter == nil)) {
                        retriedTemporaryFailure = true
                        try await backoff()
                    } else {
                        throw error
                    }
                } else if !retriedTemporaryFailure, let network = error as? URLError,
                          [.timedOut, .networkConnectionLost].contains(network.code) {
                    retriedTemporaryFailure = true
                    try await backoff()
                } else {
                    throw error
                }
            }
        }
        throw DevPipError.invalidResponse
    }

    private func exchange() async throws -> GuestAccessToken {
        var key: GuestAttestKey
        if let stored = try keys.load() {
            key = stored
        } else {
            key = GuestAttestKey(id: try await attest.generateKey(), state: .generated)
            try keys.save(key)
        }
        let challenge = try await api.guestChallenge()
        let hash = Data(SHA256.hash(data: Data(challenge.utf8)))
        let kind: GuestProofKind = key.state == .generated ? .attestation : .assertion
        let proof = try await attest.proof(for: key.id, challengeHash: hash, kind: kind)
        if kind == .attestation {
            // The server may commit even when its registration response never arrives.
            key.state = .pending
            try keys.save(key)
        }
        try Task.checkCancellation()
        let started = now()
        let token = try await api.exchangeGuestProof(challenge: challenge, keyID: key.id, kind: kind, proof: proof)
        if key.state != .registered {
            key.state = .registered
            try keys.save(key)
        }
        return GuestAccessToken(value: token.accessToken, expiresAt: started.addingTimeInterval(token.expiresInSeconds))
    }
}
#endif
