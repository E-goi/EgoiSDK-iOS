@_exported import EgoiPushCore
import FirebaseMessaging
import Foundation
import UserNotifications
import os

/// Adds E-goi's image and action buttons to a notification and reports it as received.
///
/// Use ``EgoiNotificationService`` if you don't have your own Notification Service Extension
/// class. Otherwise, create one processor per notification and forward the two calls:
///
/// ```swift
/// override func didReceive(_ request: UNNotificationRequest,
///                          withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
///     processor = NotificationContentProcessor(appGroup: "group.com.yourcompany.app")
///     processor?.process(request, contentHandler: contentHandler)
/// }
///
/// override func serviceExtensionTimeWillExpire() {
///     processor?.serviceExtensionTimeWillExpire()
/// }
/// ```
public final class NotificationContentProcessor: Sendable {
    private let appGroup: AppGroup?
    private let credentials: CredentialStoring
    private let downloader: AttachmentDownloader
    private let transport: HTTPTransport
    private let categories: CategoryStoring
    private let delivery = OSAllocatedUnfairLock<Delivery?>(initialState: nil)
    private let log = EgoiLog("extension")

    /// - Parameter appGroup: The same App Group passed to `EgoiPush.configure(_:)` in the app.
    public convenience init(appGroup: String) {
        self.init(
            appGroup: AppGroup(identifier: appGroup),
            credentials: KeychainCredentialStore(accessGroup: appGroup)
        )
    }

    package init(
        appGroup: AppGroup?,
        credentials: CredentialStoring,
        downloader: AttachmentDownloader = AttachmentDownloader(),
        transport: HTTPTransport = URLSessionTransport(),
        categories: CategoryStoring = SystemCategoryStore()
    ) {
        self.appGroup = appGroup
        self.credentials = credentials
        self.downloader = downloader
        self.transport = transport
        self.categories = categories
    }

    /// Processes the notification and calls `contentHandler` exactly once.
    public func process(_ request: UNNotificationRequest, contentHandler: @escaping (UNNotificationContent) -> Void) {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let pending = Delivery(content: content, handler: contentHandler)
        delivery.withLock { $0 = pending }

        let userInfo = request.content.userInfo
        let usesFirebaseImage = EgoiPayload.hasFirebaseImage(userInfo)
        let badge = (request.content.badge?.intValue)
        guard let message = EgoiPayload.message(from: userInfo) else {
            // Not from E-goi: let Firebase add its image, if any.
            finish(categoryIdentifier: nil, imageFile: nil, usesFirebaseImage: usesFirebaseImage)
            return
        }

        if appGroup == nil {
            log.error("App Group not available in the extension; events and buttons need it")
        }
        if let badge {
            appGroup?.store.set(badge, for: .badgeCount)
        }

        Task {
            async let received: Void = reportReceived(message)
            async let category = registerCategory(for: message)
            async let image = usesFirebaseImage ? nil : downloadImage(message.imageURL)

            let (categoryIdentifier, imageFile) = await (category, image)
            finish(categoryIdentifier: categoryIdentifier, imageFile: imageFile, usesFirebaseImage: usesFirebaseImage)
            // Delivery doesn't wait for the event; it was stored first, so the app sends it if this fails.
            await received
        }
    }

    /// The system is about to kill the extension: show what we have.
    public func serviceExtensionTimeWillExpire() {
        guard
            let delivery = delivery.withLock({ current -> Delivery? in
                defer { current = nil }
                return current
            })
        else { return }
        delivery.handler(delivery.content)
    }

    private func finish(categoryIdentifier: String?, imageFile: URL?, usesFirebaseImage: Bool) {
        guard
            let delivery = delivery.withLock({ current -> Delivery? in
                defer { current = nil }
                return current
            })
        else { return }

        if let categoryIdentifier {
            delivery.content.categoryIdentifier = categoryIdentifier
        }
        if let imageFile, let attachment = AttachmentDownloader.attachment(for: imageFile) {
            delivery.content.attachments = [attachment]
        }
        if usesFirebaseImage {
            Messaging.serviceExtension().populateNotificationContent(delivery.content, withContentHandler: delivery.handler)
        } else {
            delivery.handler(delivery.content)
        }
    }

    private func reportReceived(_ message: EgoiMessage) async {
        guard let appGroup else { return }
        guard let record = try? EventRecord(event: .received, message: message) else {
            log.info("Message \(message.hash) has no contact; received not reported")
            return
        }
        let credentials = credentials
        let transport = transport
        let outbox = EventOutbox(directory: appGroup.outboxDirectory) {
            credentials.load().map { EgoiAPIClient(credentials: $0, transport: transport) }
        }
        await outbox.enqueue(record)
        await outbox.flush()
    }

    private func registerCategory(for message: EgoiMessage) async -> String? {
        guard let appGroup else { return nil }
        return await CategoryRegistry(system: categories, store: appGroup.store).register(for: message)
    }

    private func downloadImage(_ url: URL?) async -> URL? {
        guard let url else { return nil }
        return await downloader.download(url)
    }
}

/// The content being built and the system handler that shows it. Used under a lock.
private struct Delivery: @unchecked Sendable {
    let content: UNMutableNotificationContent
    let handler: (UNNotificationContent) -> Void
}
