import Foundation
import Testing

@testable import EgoiPushCore

@Suite("Event outbox")
struct EventOutboxTests {
    let directory = temporaryDirectory()
    let transport = MockTransport()

    private func makeOutbox(
        now: @escaping @Sendable () -> Date = { Date() },
        configured: Bool = true
    ) -> EventOutbox {
        let client = EgoiAPIClient(credentials: .test, transport: transport)
        return EventOutbox(directory: directory, now: now) { configured ? client : nil }
    }

    @Test func sendsAndDeletes() async throws {
        let outbox = makeOutbox()
        await outbox.enqueue(try EventRecord(event: .received, message: .sample()))

        let remaining = await outbox.flush()

        #expect(remaining == 0)
        #expect(transport.requests.count == 1)
    }

    @Test func sameEventIsQueuedOnce() async throws {
        let outbox = makeOutbox()
        await outbox.enqueue(try EventRecord(event: .received, message: .sample()))
        await outbox.enqueue(try EventRecord(event: .received, message: .sample()))
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample()))

        #expect(await outbox.pendingRecords().count == 2)
    }

    @Test func keepsRetryableFailuresWithBackoff() async throws {
        let clock = TestClock()
        let outbox = makeOutbox(now: { clock.now })
        transport.enqueue(.status(503))
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample(), now: clock.now))

        #expect(await outbox.flush() == 1)
        let record = try #require(await outbox.pendingRecords().first?.1)
        #expect(record.attempts == 1)
        #expect(record.nextAttemptAt == clock.now.addingTimeInterval(30))

        // Not due yet: no request.
        clock.advance(10)
        #expect(await outbox.flush() == 1)
        #expect(transport.requests.count == 1)

        // Due: sent.
        clock.advance(25)
        #expect(await outbox.flush() == 0)
        #expect(transport.requests.count == 2)
    }

    @Test func dropsPermanentFailures() async throws {
        let outbox = makeOutbox()
        transport.enqueue(.status(400))
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample()))

        #expect(await outbox.flush() == 0)
    }

    @Test func dropsAfterMaxAttempts() async throws {
        let clock = TestClock()
        let client = EgoiAPIClient(credentials: .test, transport: transport)
        let outbox = EventOutbox(directory: directory, maxAttempts: 2, now: { clock.now }) { client }
        transport.enqueue(.failure(.timedOut))
        transport.enqueue(.failure(.timedOut))
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample(), now: clock.now))

        #expect(await outbox.flush() == 1)
        clock.advance(3600)
        #expect(await outbox.flush() == 0)
    }

    @Test func dropsExpiredEvents() async throws {
        let clock = TestClock()
        let outbox = makeOutbox(now: { clock.now })
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample(), now: clock.now))

        clock.advance(8 * 24 * 3600)
        #expect(await outbox.flush() == 0)
        #expect(transport.requests.isEmpty)
    }

    @Test func keepsEventsUntilConfigured() async throws {
        let outbox = makeOutbox(configured: false)
        await outbox.enqueue(try EventRecord(event: .opened, message: .sample()))

        #expect(await outbox.flush() == 1)
        #expect(transport.requests.isEmpty)
    }

    @Test func removesUnreadableFiles() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: directory.appending(path: "broken.json"))

        #expect(await makeOutbox().pendingRecords().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "broken.json").path))
    }

    @Test func eventsSurviveANewOutboxInstance() async throws {
        await makeOutbox(configured: false).enqueue(try EventRecord(event: .received, message: .sample()))
        // A different process (app vs extension) reading the same directory.
        #expect(await makeOutbox().flush() == 0)
        #expect(transport.requests.count == 1)
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)

    var now: Date { lock.withLock { current } }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}
