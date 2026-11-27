import Foundation
import UserNotifications

/// `UNUserNotificationCenter` delegate installed in automatic mode.
///
/// It handles E-goi notifications and forwards everything else to the delegate the app had set
/// before (other push SDKs, the app's own notifications), so E-goi never swallows them.
final class AutomaticNotificationProxy: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    // Written once on the main actor in `install`, then only read.
    private weak var previous: (any UNUserNotificationCenterDelegate)?
    private let presentation: UNNotificationPresentationOptions
    private let onInteraction: @Sendable @MainActor (NotificationInteraction, EgoiMessage) async -> Void

    init(
        presentation: UNNotificationPresentationOptions,
        onInteraction: @escaping @Sendable @MainActor (NotificationInteraction, EgoiMessage) async -> Void
    ) {
        self.presentation = presentation
        self.onInteraction = onInteraction
    }

    /// Becomes the notification center delegate, remembering the current one.
    @MainActor
    func install(on center: UNUserNotificationCenter = .current()) {
        let current = center.delegate
        if let current, !(current is AutomaticNotificationProxy) {
            previous = current
        } else if let earlier = current as? AutomaticNotificationProxy {
            previous = earlier.previous
        }
        center.delegate = self
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        if EgoiPayload.message(from: notification.request.content.userInfo) != nil {
            completionHandler(presentation)
            return
        }
        guard let previous,
            previous.responds(to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:)))
        else {
            completionHandler([])
            return
        }
        previous.userNotificationCenter?(center, willPresent: notification, withCompletionHandler: completionHandler)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        guard let message = EgoiPayload.message(from: response.notification.request.content.userInfo) else {
            guard let previous,
                previous.responds(
                    to: #selector(UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:)))
            else {
                completionHandler()
                return
            }
            previous.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completionHandler)
            return
        }

        let interaction = NotificationInteraction(actionIdentifier: response.actionIdentifier)
        Task { @MainActor [onInteraction] in
            await onInteraction(interaction, message)
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        previous?.userNotificationCenter?(center, openSettingsFor: notification)
    }
}
