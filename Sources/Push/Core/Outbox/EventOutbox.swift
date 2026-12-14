import Foundation

/// An event waiting to be sent to E-goi.
package struct EventRecord: Sendable, Codable, Equatable {
    package let event: EgoiEvent
    package let messageHash: String
    package let contactID: String
    package let mailingID: Int?
    package let createdAt: Date
    package var attempts: Int
    package var nextAttemptAt: Date?

    package init(event: EgoiEvent, message: EgoiMessage, now: Date = Date()) throws {
        guard let contactID = message.contactID, !contactID.isEmpty else {
            throw EgoiPushError.missingContact
        }
        self.event = event
        self.messageHash = message.hash
        self.contactID = contactID
        self.mailingID = message.mailingID
        self.createdAt = now
        self.attempts = 0
        self.nextAttemptAt = nil
    }

    /// One file per (event, message): enqueuing the same event twice keeps a single copy.
    var fileName: String {
        let safeHash = messageHash.unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? String($0) : "_" }
            .joined()
        return "\(event.rawValue)-\(safeHash).json"
    }
}

/// Persistent queue of events, stored as one file per event in the App Group container.
///
/// Both the app and the Notification Service Extension write to it, so an event survives the
/// process being suspended or killed. Separate files mean the two processes never rewrite
/// each other's data.
///
/// Sending rules:
/// - success → the file is deleted;
/// - network error, 408, 429 or 5xx → kept and retried later with exponential backoff;
/// - any other error → dropped (retrying can't fix it);
/// - after `maxAttempts` or `maxAge` → dropped.
package actor EventOutbox {
    package typealias ClientProvider = @Sendable () -> EgoiAPIClient?

    private let directory: URL
    private let client: ClientProvider
    private let now: @Sendable () -> Date
    private let maxAttempts: Int
    private let maxAge: TimeInterval
    private let log = EgoiLog("outbox")
    private var isFlushing = false

    package init(
        directory: URL,
        maxAttempts: Int = 8,
        maxAge: TimeInterval = 7 * 24 * 3600,
        now: @escaping @Sendable () -> Date = { Date() },
        client: @escaping ClientProvider
    ) {
        self.directory = directory
        self.client = client
        self.now = now
        self.maxAttempts = maxAttempts
        self.maxAge = maxAge
    }

    /// Stores the event. Call ``flush()`` to send it.
    package func enqueue(_ record: EventRecord) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: record.fileName)
            guard !FileManager.default.fileExists(atPath: url.path) else {
                log.debug("Event \(record.event.rawValue) for \(record.messageHash) already queued")
                return
            }
            try JSONEncoder().encode(record).write(to: url, options: [.atomic])
        } catch {
            log.error("Could not store event \(record.event.rawValue): \(error.localizedDescription)")
        }
    }

    /// Sends every event that is due. Returns the number of events still pending.
    @discardableResult
    package func flush() async -> Int {
        guard !isFlushing else { return pendingRecords().count }
        isFlushing = true
        defer { isFlushing = false }

        guard let client = client() else {
            log.info("Not configured yet; keeping queued events")
            return pendingRecords().count
        }

        for (url, var record) in pendingRecords() {
            let current = now()
            if current.timeIntervalSince(record.createdAt) > maxAge {
                log.info("Dropping expired event \(record.event.rawValue) for \(record.messageHash)")
                remove(url)
                continue
            }
            if let next = record.nextAttemptAt, next > current { continue }

            do {
                try await client.sendEvent(record)
                log.info("Sent event \(record.event.rawValue) for \(record.messageHash)")
                remove(url)
            } catch let error as EgoiPushError where error.isRetryable {
                record.attempts += 1
                guard record.attempts < maxAttempts else {
                    log.error("Dropping event \(record.event.rawValue) after \(record.attempts) attempts: \(error.localizedDescription)")
                    remove(url)
                    continue
                }
                // 30 s, 60 s, 120 s… capped at 1 hour.
                let delay = min(30 * pow(2, Double(record.attempts - 1)), 3600)
                record.nextAttemptAt = current.addingTimeInterval(delay)
                try? JSONEncoder().encode(record).write(to: url, options: [.atomic])
                log.info("Event \(record.event.rawValue) will be retried in \(Int(delay)) s: \(error.localizedDescription)")
            } catch {
                log.error("Dropping event \(record.event.rawValue) for \(record.messageHash): \(error.localizedDescription)")
                remove(url)
            }
        }
        return pendingRecords().count
    }

    package func pendingRecords() -> [(URL, EventRecord)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return
            files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> (URL, EventRecord)? in
                guard let data = try? Data(contentsOf: url),
                    let record = try? JSONDecoder().decode(EventRecord.self, from: data)
                else {
                    // Unreadable file: remove it so it doesn't block the queue forever.
                    try? FileManager.default.removeItem(at: url)
                    return nil
                }
                return (url, record)
            }
            .sorted { $0.1.createdAt < $1.1.createdAt }
    }

    private func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
