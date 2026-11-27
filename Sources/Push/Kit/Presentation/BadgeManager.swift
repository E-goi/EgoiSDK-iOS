import Foundation
import UserNotifications

/// Keeps the app icon badge consistent with E-goi notifications.
///
/// iOS 17 has no supported way to read the badge, so the SDK keeps its own count in the App Group.
/// The Notification Service Extension updates it with the `badge` value of each push, and local
/// geopush notifications add one.
@MainActor
final class BadgeManager {
    typealias BadgeSetter = @Sendable (Int) async -> Void

    private let policy: EgoiPush.Configuration.BadgePolicy
    private let store: SharedStore
    private let setBadge: BadgeSetter

    init(
        policy: EgoiPush.Configuration.BadgePolicy,
        store: SharedStore,
        setBadge: @escaping BadgeSetter = { try? await UNUserNotificationCenter.current().setBadgeCount($0) }
    ) {
        self.policy = policy
        self.store = store
        self.setBadge = setBadge
    }

    var count: Int { store.value(Int.self, for: .badgeCount) ?? 0 }

    /// Badge value for a new local notification. Returns `nil` when the policy is `.none`.
    func nextValueForLocalNotification() -> Int? {
        guard policy != .none else { return nil }
        let next = count + 1
        store.set(next, for: .badgeCount)
        return next
    }

    func didOpenNotification() async {
        switch policy {
        case .none:
            return
        case .resetOnOpen:
            await set(0)
        case .decrementOnOpen:
            await set(max(0, count - 1))
        }
    }

    private func set(_ value: Int) async {
        store.set(value, for: .badgeCount)
        await setBadge(value)
    }
}
