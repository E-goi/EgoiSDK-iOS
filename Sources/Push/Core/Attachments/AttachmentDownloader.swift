import Foundation
import UniformTypeIdentifiers
import UserNotifications

/// Downloads campaign images for notification attachments.
///
/// Rules: https only, a time limit, a size limit (the system rejects images over 10 MB) and an
/// image MIME type. Any failure returns `nil` and the notification is shown without the image.
package struct AttachmentDownloader: Sendable {
    package static let maxBytes: Int64 = 10 * 1024 * 1024

    private let session: URLSession
    private let timeout: TimeInterval
    private let log = EgoiLog("attachments")

    package init(session: URLSession = .shared, timeout: TimeInterval = 10) {
        self.session = session
        self.timeout = timeout
    }

    /// Downloads the image into a temporary file with the right extension.
    package func download(_ url: URL) async -> URL? {
        guard url.scheme?.lowercased() == "https" else {
            log.info("Ignoring image with non-https URL")
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(UserAgent.value, forHTTPHeaderField: "User-Agent")

        do {
            let (temporary, response) = try await session.download(for: request)
            defer { try? FileManager.default.removeItem(at: temporary) }

            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                log.info("Image download failed with a non-2xx response")
                return nil
            }
            let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            guard size > 0, size <= Self.maxBytes else {
                log.info("Image ignored: size \(size) bytes")
                return nil
            }
            guard let type = Self.imageType(mimeType: http.mimeType, url: url),
                let fileExtension = type.preferredFilenameExtension
            else {
                log.info("Image ignored: unsupported type \(http.mimeType ?? "unknown")")
                return nil
            }

            let directory = FileManager.default.temporaryDirectory
                .appending(path: "egoi-attachments", directoryHint: .isDirectory)
                .appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appending(path: "image.\(fileExtension)")
            try FileManager.default.moveItem(at: temporary, to: destination)
            return destination
        } catch {
            log.info("Image download failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Builds the attachment. The system moves the file into its own storage.
    package static func attachment(for fileURL: URL) -> UNNotificationAttachment? {
        try? UNNotificationAttachment(identifier: "egoi.image", url: fileURL, options: nil)
    }

    static func imageType(mimeType: String?, url: URL) -> UTType? {
        let supported: [UTType] = [.jpeg, .png, .gif, .heic, .webP]
        if let mimeType, let type = UTType(mimeType: mimeType), supported.contains(where: type.conforms(to:)) {
            return type
        }
        // Some CDNs answer application/octet-stream; fall back to the URL extension.
        if let type = UTType(filenameExtension: url.pathExtension), supported.contains(where: type.conforms(to:)) {
            return type
        }
        return nil
    }
}
