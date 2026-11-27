import Foundation
import Security

/// Stores ``Credentials`` securely. Keychain in production, memory in tests.
package protocol CredentialStoring: Sendable {
    func load() -> Credentials?
    func save(_ credentials: Credentials) throws
    func delete()
}

/// Keeps the credentials in the Keychain, in an access group equal to the App Group identifier,
/// so the Notification Service Extension can read them with no extra entitlement.
///
/// Items are readable after the first unlock, because pushes arrive while the device is locked.
package struct KeychainCredentialStore: CredentialStoring {
    private let accessGroup: String?
    private let service = "com.egoiapp.pushkit"
    private let account = "credentials"

    /// - Parameter accessGroup: The App Group identifier. `nil` uses the app's default group (tests, simulator).
    package init(accessGroup: String?) {
        self.accessGroup = accessGroup
    }

    package func load() -> Credentials? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    package func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        var status = SecItemUpdate(baseQuery() as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery()
            item.merge(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw EgoiPushError.invalidConfiguration(
                "could not store the credentials in the Keychain (OSStatus \(status)). Check that the App Group '\(accessGroup ?? "-")' is enabled for this target."
            )
        }
    }

    package func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

package final class InMemoryCredentialStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: Credentials?

    package init(_ credentials: Credentials? = nil) {
        self.credentials = credentials
    }

    package func load() -> Credentials? { lock.withLock { credentials } }
    package func save(_ credentials: Credentials) throws { lock.withLock { self.credentials = credentials } }
    package func delete() { lock.withLock { credentials = nil } }
}
