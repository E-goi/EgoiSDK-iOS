import Foundation
import UserNotifications

/// Identifiers of the action buttons the SDK adds to notifications.
package enum EgoiActionIdentifier {
    package static let confirm = "egoi.confirm"
    package static let close = "egoi.close"
    /// Identifiers used by SDK 2.x and its sample extension. Still handled.
    package static let legacyConfirm = "confirm"
    package static let legacyClose = "close"

    package static func categoryIdentifier(for hash: String) -> String { "egoi.\(hash)" }
}

/// What a notification category looks like, as a `Sendable` value.
package struct CategoryDescriptor: Sendable, Equatable {
    package let identifier: String
    package let confirmTitle: String
    package let cancelTitle: String
}

/// The notification categories registered with the system. Swapped for a fake in tests.
package protocol CategoryStoring: Sendable {
    func identifiers() async -> Set<String>
    func upsert(_ descriptor: CategoryDescriptor) async
    func remove(_ identifiers: Set<String>) async
}

package struct SystemCategoryStore: CategoryStoring {
    package init() {}

    package func identifiers() async -> Set<String> {
        Set(await UNUserNotificationCenter.current().notificationCategories().map(\.identifier))
    }

    package func upsert(_ descriptor: CategoryDescriptor) async {
        let center = UNUserNotificationCenter.current()
        let confirm = UNNotificationAction(
            identifier: EgoiActionIdentifier.confirm,
            title: descriptor.confirmTitle,
            options: [.foreground]
        )
        let close = UNNotificationAction(
            identifier: EgoiActionIdentifier.close,
            title: descriptor.cancelTitle,
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: descriptor.identifier,
            actions: [confirm, close],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        var categories = await center.notificationCategories().filter { $0.identifier != descriptor.identifier }
        categories.insert(category)
        center.setNotificationCategories(categories)
    }

    package func remove(_ identifiers: Set<String>) async {
        let center = UNUserNotificationCenter.current()
        let categories = await center.notificationCategories()
        let kept = categories.filter { !identifiers.contains($0.identifier) }
        if kept.count != categories.count {
            center.setNotificationCategories(kept)
        }
    }
}

/// Creates one category per message with action buttons, and removes it once it's no longer needed.
///
/// `setNotificationCategories` is asynchronous inside the system, and a notification that names a
/// category the system doesn't know yet is shown without buttons. Instead of sleeping for a fixed
/// time, ``register(for:)`` waits until the category is visible (up to `visibilityTimeout`).
package actor CategoryRegistry {
    private let system: CategoryStoring
    private let store: SharedStore
    private let now: @Sendable () -> Date
    private let visibilityTimeout: Duration
    private let log = EgoiLog("categories")

    package init(
        system: CategoryStoring = SystemCategoryStore(),
        store: SharedStore,
        visibilityTimeout: Duration = .seconds(1),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.system = system
        self.store = store
        self.visibilityTimeout = visibilityTimeout
        self.now = now
    }

    /// Registers the action buttons of `message`. Returns the category identifier to set on the
    /// notification content, or `nil` when the message has no action.
    package func register(for message: EgoiMessage) async -> String? {
        guard let action = message.action else { return nil }

        let identifier = EgoiActionIdentifier.categoryIdentifier(for: message.hash)
        await system.upsert(
            CategoryDescriptor(
                identifier: identifier,
                confirmTitle: action.title,
                cancelTitle: action.cancelTitle
            ))
        track(identifier)

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: visibilityTimeout)
        while clock.now < deadline {
            if await system.identifiers().contains(identifier) { return identifier }
            try? await Task.sleep(for: .milliseconds(50))
        }
        log.info("Category \(identifier) not visible after \(visibilityTimeout); buttons may be missing")
        return identifier
    }

    /// Removes the category of a message after the user interacted with it.
    package func remove(forMessageHash hash: String) async {
        let identifier = EgoiActionIdentifier.categoryIdentifier(for: hash)
        // SDK 2.x used the bare hash and a "temp_cat" category.
        await system.remove([identifier, hash, "temp_cat"])
        var tracked = trackedCategories()
        tracked[identifier] = nil
        store.set(tracked, for: .categories)
    }

    /// Removes categories created more than `age` ago (the notification was never opened).
    package func prune(olderThan age: TimeInterval = 7 * 24 * 3600) async {
        let limit = now().addingTimeInterval(-age)
        var tracked = trackedCategories()
        let stale = Set(tracked.filter { $0.value < limit }.keys)
        guard !stale.isEmpty else { return }
        await system.remove(stale)
        stale.forEach { tracked[$0] = nil }
        store.set(tracked, for: .categories)
        log.debug("Pruned \(stale.count) stale categories")
    }

    private func track(_ identifier: String) {
        var tracked = trackedCategories()
        tracked[identifier] = now()
        store.set(tracked, for: .categories)
    }

    private func trackedCategories() -> [String: Date] {
        store.value([String: Date].self, for: .categories) ?? [:]
    }
}
