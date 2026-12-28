import Foundation
import Security

/// One atomic, subject-bound credential snapshot for background work.
/// Token and owner are stored together to prevent cross-account mismatches.
struct BackgroundSessionSnapshot: Codable, Equatable {
    let accessToken: String
    let userId: String
    let expiresAt: Date
}

enum KeychainStore {
    private static let service = "com.credisafe.ios.session"

    static func save(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        // Update an existing credential in place. Deleting before adding creates
        // a failure window where a transient Keychain error destroys the only
        // refresh token that can keep the server session alive.
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw CrediSafeError.storage("Keychain update failed (\(updateStatus)).")
        }

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw CrediSafeError.storage("Keychain write failed (\(addStatus)).")
        }
    }

    static func load(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func saveBackgroundSession(_ snapshot: BackgroundSessionSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        guard let value = String(data: data, encoding: .utf8) else {
            throw CrediSafeError.storage("Could not encode the background session snapshot.")
        }
        // A single Keychain item is the atomic handoff between foreground and
        // background work. Never reconstruct this pair from separate stores.
        try save(value, account: "background_session")
    }

    static func loadBackgroundSession() -> BackgroundSessionSnapshot? {
        guard let value = load("background_session"),
              let data = value.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(BackgroundSessionSnapshot.self, from: data)
    }

    static func delete(account: String) {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ] as CFDictionary)
    }

    static func deleteAll() {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ] as CFDictionary)
    }

    static var deviceId: String {
        let key = "credisafe_installation_id"
        if let value = UserDefaults.standard.string(forKey: key) { return value }
        let value = UUID().uuidString.lowercased()
        UserDefaults.standard.set(value, forKey: key)
        return value
    }
}
