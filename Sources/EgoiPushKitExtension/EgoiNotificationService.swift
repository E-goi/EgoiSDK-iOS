import Foundation
import UserNotifications

/// Ready-made Notification Service Extension for E-goi pushes.
///
/// Make your extension's principal class inherit from it and give it the App Group:
///
/// ```swift
/// import EgoiPushKitExtension
///
/// final class NotificationService: EgoiNotificationService {
///     override var appGroup: String { "group.com.yourcompany.app" }
/// }
/// ```
///
/// Instead of overriding `appGroup`, you can add the `EgoiPushAppGroup` key to the extension's Info.plist.
open class EgoiNotificationService: UNNotificationServiceExtension {
    private var processor: NotificationContentProcessor?

    /// App Group shared with the app. Defaults to the `EgoiPushAppGroup` Info.plist key.
    open var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey: "EgoiPushAppGroup") as? String ?? ""
    }

    override open func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let processor = NotificationContentProcessor(appGroup: appGroup)
        self.processor = processor
        processor.process(request, contentHandler: contentHandler)
    }

    override open func serviceExtensionTimeWillExpire() {
        processor?.serviceExtensionTimeWillExpire()
    }
}
