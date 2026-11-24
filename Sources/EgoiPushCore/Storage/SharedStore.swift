import Foundation

/// Raw key-value storage. `UserDefaults` in production, a dictionary in tests.
package protocol KeyValueStore: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

/// `UserDefaults` of the App Group, so the app and the extension see the same values.
/// `UserDefaults` is thread-safe; it just isn't annotated as `Sendable`.
package final class UserDefaultsStore: KeyValueStore, @unchecked Sendable {
    private let defaults: UserDefaults

    package init?(suiteName: String) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
        self.defaults = defaults
    }

    package func data(forKey key: String) -> Data? { defaults.data(forKey: key) }

    package func set(_ data: Data?, forKey key: String) {
        if let data { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

package final class InMemoryStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    package init() {}

    package func data(forKey key: String) -> Data? { lock.withLock { values[key] } }
    package func set(_ data: Data?, forKey key: String) { lock.withLock { values[key] = data } }
}

/// Typed, `Codable` access to the shared store. All keys live under `egoi.pushkit.`.
package struct SharedStore: Sendable {
    package enum Key: String, Sendable {
        case baseURL
        case tokenState
        case categories
        case geoPushes
        case badgeCount
    }

    private let backing: KeyValueStore

    package init(backing: KeyValueStore) {
        self.backing = backing
    }

    package func value<T: Decodable>(_ type: T.Type, for key: Key) -> T? {
        guard let data = backing.data(forKey: storageKey(key)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    package func set<T: Encodable>(_ value: T?, for key: Key) {
        let data = value.flatMap { try? JSONEncoder().encode($0) }
        backing.set(data, forKey: storageKey(key))
    }

    private func storageKey(_ key: Key) -> String { "egoi.pushkit.\(key.rawValue)" }
}

/// Files and settings shared by the app and the extension.
package struct AppGroup: Sendable {
    package let identifier: String
    package let containerURL: URL
    package let store: SharedStore

    /// Returns `nil` when the App Group isn't in the target's entitlements.
    package init?(identifier: String) {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier),
            let defaults = UserDefaultsStore(suiteName: identifier)
        else { return nil }
        self.identifier = identifier
        self.containerURL = container.appending(path: "EgoiPushKit", directoryHint: .isDirectory)
        self.store = SharedStore(backing: defaults)
    }

    package init(identifier: String, containerURL: URL, store: SharedStore) {
        self.identifier = identifier
        self.containerURL = containerURL
        self.store = store
    }

    package var outboxDirectory: URL { containerURL.appending(path: "Outbox", directoryHint: .isDirectory) }
}
