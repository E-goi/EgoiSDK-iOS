import EgoiPushKit
import Foundation
import Observation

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
