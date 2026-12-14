import Foundation

@testable import EgoiPushCore
@testable import EgoiPushKit

final class KitMockTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [Int]
    private var recorded: [URLRequest] = []

    init(_ statuses: [Int] = []) {
        self.statuses = statuses
    }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func enqueue(_ status: Int) { lock.withLock { statuses.append(status) } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let status: Int = lock.withLock {
            recorded.append(request)
            return statuses.isEmpty ? 202 : statuses.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(#"{"success":true}"#.utf8), response)
    }
}

extension URLRequest {
    var body: [String: Any] {
        guard let httpBody, let object = try? JSONSerialization.jsonObject(with: httpBody) else { return [:] }
        return object as? [String: Any] ?? [:]
    }
}

func makeClient(_ transport: HTTPTransport) -> EgoiAPIClient {
    EgoiAPIClient(
        credentials: Credentials(appID: "app-1", sdkKey: "key", baseURL: URL(string: "https://api.example.com")!),
        transport: transport
    )
}

func geoMessage(
    hash: String,
    lifetime: TimeInterval? = nil,
    window: TimeWindow? = nil
) -> EgoiMessage {
    EgoiMessage(
        hash: hash,
        title: "Near you",
        body: "Come in",
        contactID: "c-1",
        geo: GeoTrigger(latitude: 41.15, longitude: -8.62, radius: 100, lifetime: lifetime, timeWindow: window)
    )
}

final class MutableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = date }

    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    func set(_ date: Date) { lock.withLock { current = date } }
}

actor FakeGeoMonitor: GeoMonitoring {
    private(set) var areas: [String: (Double, Double, Double)] = [:]
    private var continuation: AsyncStream<GeoEvent>.Continuation?

    func events() async -> AsyncStream<GeoEvent> {
        let (stream, continuation) = AsyncStream<GeoEvent>.makeStream()
        self.continuation = continuation
        return stream
    }

    func add(identifier: String, latitude: Double, longitude: Double, radius: Double) async {
        areas[identifier] = (latitude, longitude, radius)
    }

    func remove(identifier: String) async {
        areas[identifier] = nil
    }

    func identifiers() async -> [String] { Array(areas.keys) }

    func seed(_ identifier: String) { areas[identifier] = (0, 0, 1) }

    func emit(_ event: GeoEvent) { continuation?.yield(event) }
}
