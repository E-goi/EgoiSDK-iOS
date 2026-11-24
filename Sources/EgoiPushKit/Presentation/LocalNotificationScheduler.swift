import Foundation
import UserNotifications

/// Shows a local notification for a message (used by geopush).
struct LocalNotificationScheduler: Sendable {
    let categories: CategoryRegistry
    let downloader: AttachmentDownloader

    /// Schedules the notification at once. The image is optional: if it can't be downloaded,
    /// the notification is shown without it.
    func show(_ message: EgoiMessage, badge: Int?) async throws {
        async let category = categories.register(for: message)
        async let imageFile = downloadImage(message.imageURL)

        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        content.userInfo = EgoiPayload.userInfo(for: message)
        if let badge { content.badge = NSNumber(value: badge) }
        if let identifier = await category { content.categoryIdentifier = identifier }
        if let file = await imageFile, let attachment = AttachmentDownloader.attachment(for: file) {
            content.attachments = [attachment]
        }

        let request = UNNotificationRequest(identifier: message.hash, content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(request)
    }

    private func downloadImage(_ url: URL?) async -> URL? {
        guard let url else { return nil }
        return await downloader.download(url)
    }
}
