import EgoiPushKit
import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class ExampleModel {
    struct Entry: Identifiable {
        let id = UUID()
        let date = Date()
        let text: String
    }

    var entries: [Entry] = []
    var lastDeepLink: URL?
    /// When on, the app shows its own SwiftUI dialog instead of the SDK's alert.
    var useCustomDialog = false
    var pendingDialog: EgoiMessage?

    func log(_ text: String) {
        entries.insert(Entry(text: text), at: 0)
        if entries.count > 100 { entries.removeLast() }
    }

    /// The simulator never runs the Notification Service Extension, which is what registers the action buttons.
    /// This registers the same categories (same identifiers, options and button titles) for the sample payloads
    /// `action-buttons-*.apns`, so the buttons and the dismiss action can be tried without a device.
    func registerSimulatedButtons() async {
        let center = UNUserNotificationCenter.current()
        var categories = await center.notificationCategories()
        for hash in ["sim-btn-0400", "sim-btn-0401", "sim-btn-0402"] {
            let confirm = UNNotificationAction(identifier: "egoi.confirm", title: "See offers", options: [.foreground])
            let close = UNNotificationAction(identifier: "egoi.close", title: "Not now", options: [.destructive])
            categories.insert(
                UNNotificationCategory(
                    identifier: "egoi.\(hash)", actions: [confirm, close], intentIdentifiers: [], options: [.customDismissAction]))
        }
        center.setNotificationCategories(categories)
        log("Registered the action buttons for sim-btn-0400…0402")
    }

    /// The simulator can't deliver a silent push, so this hands the SDK the payload a geopush carries.
    func simulateGeoPush() async {
        let userInfo: [AnyHashable: Any] = [
            "aps": [
                "content-available": 1,
                "title": "You're near our store",
                "body": "Show this message for a free coffee",
                "message-hash": "sim-geo-\(Int(Date().timeIntervalSince1970))",
                "mailing-id": "5",
                "contact-id": "sim-contact",
                "latitude": "41.1579",
                "longitude": "-8.6291",
                "radius": "200",
                "duration": "86400000",
            ]
        ]
        let result = await EgoiPush.shared.didReceiveRemoteNotification(userInfo)
        log(result == nil ? "Geopush payload not recognised" : "Geopush payload handed to the SDK")
    }
}
