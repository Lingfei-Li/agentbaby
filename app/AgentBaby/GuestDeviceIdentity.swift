#if DEBUG
import DeviceCheck
import Foundation
import Security

struct AppleGuestAppAttest: GuestAppAttest {
    static var isSupported: Bool {
        #if AGENTBABY_APP_ATTEST
        DCAppAttestService.shared.isSupported
        #else
        false
        #endif
    }

    func generateKey() async throws -> String {
        try await DCAppAttestService.shared.generateKey()
    }

    func proof(for keyID: String, challengeHash: Data, kind: GuestProofKind) async throws -> Data {
        switch kind {
        case .attestation:
            try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: challengeHash)
        case .assertion:
            try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: challengeHash)
        }
    }

    func isInvalidKey(_ error: Error) -> Bool {
        (error as? DCError)?.code == .invalidKey
    }
}

struct KeychainGuestAttestKeys: GuestAttestKeyStore {
    private struct StorageError: Error {}
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.agentbaby.guest-app-attest",
        kSecAttrAccount as String: DevPipAPI.origin.absoluteString
    ]

    func load() throws -> GuestAttestKey? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw StorageError() }
        return try JSONDecoder().decode(GuestAttestKey.self, from: data)
    }

    func save(_ key: GuestAttestKey) throws {
        let value = [kSecValueData as String: try JSONEncoder().encode(key)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var item = query.merging(value) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw StorageError() }
        } else if status != errSecSuccess {
            throw StorageError()
        }
    }

    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StorageError() }
    }
}
extension GuestPipSession {
    static let dev = GuestPipSession(attest: AppleGuestAppAttest(), keys: KeychainGuestAttestKeys())
}
#endif
