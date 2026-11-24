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
}
