import Foundation
import Testing
import UserNotifications

@testable import EgoiPushCore
@testable import EgoiPushKitExtension

/// Runs the real extension logic in the test process. The simulator never launches the Notification
/// Service Extension for `simctl push`, so this is what covers it without a device.
@Suite("Notification content processor", .serialized)
struct NotificationContentProcessorTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "egoi-ext-\(UUID().uuidString)", directoryHint: .isDirectory)
    let store = SharedStore(backing: InMemoryStore())
    let transport = RecordingTransport()
    let categories = RecordingCategories()

    private func makeProcessor(
        credentials: Credentials? = Self.credentials,
        withGroup: Bool = true,
        downloader: AttachmentDownloader = AttachmentDownloader()
    ) -> NotificationContentProcessor {
        NotificationContentProcessor(
            appGroup: withGroup ? AppGroup(identifier: "group.test", containerURL: directory, store: store) : nil,
            credentials: InMemoryCredentialStore(credentials),
            downloader: downloader,
            transport: transport,
            categories: categories
        )
    }

    static let credentials = Credentials(appID: "app-1", sdkKey: "key", baseURL: URL(string: "https://api.example.com")!)

    private func request(_ userInfo: [AnyHashable: Any]) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Title"
        content.userInfo = userInfo
        return UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    }

    private func aps(hash: String = "ext-1", contact: String? = "contact-1", actions: String? = nil) -> [AnyHashable: Any] {
        var aps: [String: Any] = [
            "title": "Title", "body": "Body", "message-hash": hash, "mailing-id": "7", "mutable-content": 1,
        ]
        if let contact { aps["contact-id"] = contact }
        if let actions { aps["actions"] = actions }
        return ["aps": aps]
    }

    /// Runs the processor and returns what the system would show.
    private func run(_ processor: NotificationContentProcessor, _ request: UNNotificationRequest) async -> (UNNotificationContent, Int) {
        let box = HandlerBox()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            processor.process(request) { content in
                box.record(content)
                continuation.resume()
            }
        }
        return (box.content!, box.calls)
    }

    @Test func reportsReceivedAndDeliversOnce() async throws {
        let (content, calls) = await run(makeProcessor(), request(aps()))
        #expect(calls == 1)
        #expect(content.title == "Title")

        try await transport.waitForRequests(1)
        let sent = try #require(transport.requests.first)
        #expect(sent.url?.path == "/push/apps/app-1/event")
        #expect(sent.value(forHTTPHeaderField: "X-Egoi-Push-Key") == "key")
        #expect(sent.value(forHTTPHeaderField: "Apikey") == nil)
        #expect(sent.jsonBody["event"] as? String == "received")
        #expect(sent.jsonBody["message_hash"] as? String == "ext-1")
        #expect(sent.jsonBody["contact"] as? String == "contact-1")
    }

    @Test func addsActionButtonsCategory() async throws {
        let actions = #"{"type":"url","text":"See offers","url":"https://www.e-goi.com","text-cancel":"Not now"}"#
        let (content, _) = await run(makeProcessor(), request(aps(hash: "ext-2", actions: actions)))

        #expect(content.categoryIdentifier == "egoi.ext-2")
        #expect(await categories.descriptors["egoi.ext-2"]?.confirmTitle == "See offers")
        #expect(await categories.descriptors["egoi.ext-2"]?.cancelTitle == "Not now")
    }

    @Test func attachesTheImage() async throws {
        let png = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg=="))
        ImageStub.reply = (png, "image/png", 200)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageStub.self]
        let processor = makeProcessor(downloader: AttachmentDownloader(session: URLSession(configuration: configuration)))
        var info = aps(hash: "ext-img")
        var inner = info["aps"] as! [String: Any]
        inner["image"] = "https://cdn.example.com/pic.png"
        info["aps"] = inner

        let (content, calls) = await run(processor, request(info))

        #expect(calls == 1)
        #expect(content.attachments.count == 1)
    }

    @Test func aFailedImageDownloadStillDeliversTheNotification() async throws {
        ImageStub.reply = (Data(), "text/html", 404)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageStub.self]
        let processor = makeProcessor(downloader: AttachmentDownloader(session: URLSession(configuration: configuration)))
        var info = aps(hash: "ext-img2")
        var inner = info["aps"] as! [String: Any]
        inner["image"] = "https://cdn.example.com/missing.png"
        info["aps"] = inner

        let (content, calls) = await run(processor, request(info))

        #expect(calls == 1)
        #expect(content.attachments.isEmpty)
    }

    @Test func notFromEgoiIsDeliveredUntouchedAndNothingIsSent() async throws {
        let other: [AnyHashable: Any] = ["aps": ["alert": "Hi"], "gcm.message_id": "1"]
        let (content, calls) = await run(makeProcessor(), request(other))

        #expect(calls == 1)
        #expect(content.categoryIdentifier.isEmpty)
        try await Task.sleep(for: .milliseconds(300))
        #expect(transport.requests.isEmpty)
    }

    @Test func noContactStillDeliversWithoutAnEvent() async throws {
        let (_, calls) = await run(makeProcessor(), request(aps(contact: nil)))

        #expect(calls == 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(transport.requests.isEmpty)
    }

    @Test func failedSendKeepsTheEventForTheApp() async throws {
        transport.fail = true
        let (_, calls) = await run(makeProcessor(), request(aps(hash: "ext-3")))
        #expect(calls == 1)
        try await transport.waitForRequests(1)

        // The record stays in the shared outbox so the app sends it later.
        try await Task.sleep(for: .milliseconds(300))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.appending(path: "Outbox").path)) ?? []
        #expect(!files.isEmpty)
    }

    @Test func noCredentialsStillDeliversAndKeepsTheEvent() async throws {
        let (_, calls) = await run(makeProcessor(credentials: nil), request(aps(hash: "ext-4")))
        #expect(calls == 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(transport.requests.isEmpty)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.appending(path: "Outbox").path)) ?? []
        #expect(!files.isEmpty)
    }

    @Test func expiryDeliversOnceEvenIfCalledTwice() async {
        let processor = makeProcessor()
        let box = HandlerBox()
        processor.process(request(aps(hash: "ext-5"))) { box.record($0) }
        processor.serviceExtensionTimeWillExpire()
        processor.serviceExtensionTimeWillExpire()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(box.calls == 1)
    }
}

// MARK: - Test doubles

final class HandlerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _content: UNNotificationContent?
    private var _calls = 0
    func record(_ content: UNNotificationContent) {
        lock.withLock {
            _content = content
            _calls += 1
        }
    }
    var content: UNNotificationContent? { lock.withLock { _content } }
    var calls: Int { lock.withLock { _calls } }
}

final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    var fail = false

    var requests: [URLRequest] { lock.withLock { recorded } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { recorded.append(request) }
        if fail { throw URLError(.notConnectedToInternet) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 202, httpVersion: nil, headerFields: nil)!
        return (Data(#"{"success":true}"#.utf8), response)
    }

    func waitForRequests(_ count: Int, timeout: Duration = .seconds(3)) async throws {
        let deadline = ContinuousClock.now + timeout
        while requests.count < count {
            if ContinuousClock.now > deadline { throw WaitTimeout() }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

struct WaitTimeout: Error {}

actor RecordingCategories: CategoryStoring {
    private(set) var descriptors: [String: CategoryDescriptor] = [:]
    func identifiers() async -> Set<String> { Set(descriptors.keys) }
    func upsert(_ descriptor: CategoryDescriptor) async { descriptors[descriptor.identifier] = descriptor }
    func remove(_ identifiers: Set<String>) async { identifiers.forEach { descriptors[$0] = nil } }
}

extension URLRequest {
    var jsonBody: [String: Any] {
        guard let httpBody, let object = try? JSONSerialization.jsonObject(with: httpBody) else { return [:] }
        return object as? [String: Any] ?? [:]
    }
}

/// Answers every request with one canned reply, so image downloads never touch the network.
final class ImageStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (Data, String, Int) = (Data(), "image/png", 200)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (data, type, status) = Self.reply
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
