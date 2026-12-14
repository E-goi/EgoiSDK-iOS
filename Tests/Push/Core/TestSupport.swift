import Foundation
import Testing

@testable import EgoiPushCore

enum Fixture {
    static func userInfo(_ name: String) throws -> [AnyHashable: Any] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try #require(object as? [AnyHashable: Any])
    }
}

/// Records requests and answers with queued responses.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    enum Reply: Sendable {
        case status(Int, json: String = #"{"success":true}"#)
        case failure(URLError.Code)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var recorded: [URLRequest] = []

    init(_ replies: [Reply] = []) {
        self.replies = replies
    }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func enqueue(_ reply: Reply) {
        lock.withLock { replies.append(reply) }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply = lock.withLock {
            recorded.append(request)
            return replies.isEmpty ? .status(202) : replies.removeFirst()
        }
        switch reply {
        case .status(let code, let json):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        case .failure(let code):
            throw URLError(code)
        }
    }
}

extension URLRequest {
    var jsonBody: [String: Any] {
        guard let httpBody, let object = try? JSONSerialization.jsonObject(with: httpBody) else { return [:] }
        return object as? [String: Any] ?? [:]
    }
}

extension Credentials {
    static let test = Credentials(appID: "app-1", sdkKey: "sdk-key-secret", baseURL: URL(string: "https://api.example.com")!)
}

extension EgoiMessage {
    static func sample(
        hash: String = "hash-1",
        contactID: String? = "contact-1",
        action: EgoiAction? = nil,
        geo: GeoTrigger? = nil
    ) -> EgoiMessage {
        EgoiMessage(hash: hash, title: "Title", body: "Body", mailingID: 10, contactID: contactID, action: action, geo: geo)
    }
}

func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "egoi-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
}
