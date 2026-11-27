import Foundation
import UserNotifications

/// What the user did with a notification.
enum NotificationInteraction: Equatable {
    case tap
    case confirm
    case cancel
    case other(String)

    init(actionIdentifier: String) {
        switch actionIdentifier {
        case UNNotificationDefaultActionIdentifier:
            self = .tap
        case EgoiActionIdentifier.confirm, EgoiActionIdentifier.legacyConfirm:
            self = .confirm
        case EgoiActionIdentifier.close, EgoiActionIdentifier.legacyClose, UNNotificationDismissActionIdentifier:
            self = .cancel
        default:
            self = .other(actionIdentifier)
        }
    }
}

/// Decides what to do when the user interacts with an E-goi notification.
@MainActor
final class NotificationRouter {
    struct Handlers {
        /// Show the call-to-action dialog.
        var showDialog: @MainActor (EgoiMessage) async -> Void
        /// Report "opened" and open the action link.
        var performAction: @MainActor (EgoiMessage) async -> Void
        /// Report an event.
        var track: @MainActor (EgoiEvent, EgoiMessage) async -> Void
        /// Tell the app a notification without an action was opened.
        var didOpen: @MainActor (EgoiMessage) -> Void
        /// Remove the message's category and update the badge.
        var cleanUp: @MainActor (EgoiMessage) async -> Void
    }

    private let handlers: Handlers

    init(handlers: Handlers) {
        self.handlers = handlers
    }

    func handle(_ interaction: NotificationInteraction, message: EgoiMessage) async {
        switch interaction {
        case .tap:
            if message.action != nil {
                await handlers.showDialog(message)
            } else {
                await handlers.track(.opened, message)
                handlers.didOpen(message)
            }
        case .confirm:
            await handlers.performAction(message)
        case .cancel:
            await handlers.track(.canceled, message)
        case .other:
            break
        }
        await handlers.cleanUp(message)
    }
}
