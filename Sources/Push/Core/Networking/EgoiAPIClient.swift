import Foundation

/// Sends an HTTP request. Swapped for a fake in tests.
package protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

package struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    package init(session: URLSession = .shared) {
        self.session = session
    }

    package func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw EgoiPushError.network("Not an HTTP response")
        }
        return (data, http)
    }
}

/// What the SDK needs to call E-goi. Shared between the app and the extension through the Keychain.
package struct Credentials: Sendable, Codable, Equatable {
    package let appID: String
    /// Push-scoped key of the E-goi push app. It can only register tokens and events for `appID`.
    package let sdkKey: String
    package let baseURL: URL

    package init(appID: String, sdkKey: String, baseURL: URL) {
        self.appID = appID
        self.sdkKey = sdkKey
        self.baseURL = baseURL
    }
}

/// A contact field used to link the device to an existing contact (for example `email`).
package struct ContactIdentity: Sendable, Codable, Hashable {
    package let field: String
    package let value: String

    package init(field: String, value: String) {
        self.field = field
        self.value = value
    }
}

/// Client for the E-goi push API (`/push/apps/{appId}/token` and `/push/apps/{appId}/event`).
package struct EgoiAPIClient: Sendable {
    /// Header carrying the push-scoped SDK key. Must match api-v3 (Push module).
    package static let sdkKeyHeader = "X-Egoi-Push-Key"
    package static let productionURL = URL(string: "https://api.egoiapp.com")!

    private let credentials: Credentials
    private let transport: HTTPTransport
    private let userAgent: String
    private let timeout: TimeInterval

    package init(
        credentials: Credentials,
        transport: HTTPTransport = URLSessionTransport(),
        userAgent: String = UserAgent.value,
        timeout: TimeInterval = 20
    ) {
        self.credentials = credentials
        self.transport = transport
        self.userAgent = userAgent
        self.timeout = timeout
    }

    /// Registers (or updates) the Firebase token, optionally linked to a contact.
    package func registerToken(_ token: String, identity: ContactIdentity?) async throws {
        var body: [String: Any] = ["token": token, "os": "ios"]
        if let identity {
            body["two_steps_data"] = ["field": identity.field, "value": identity.value]
        }
        try await post(path: "token", body: body, confirmation: .successFlag)
    }

    package func sendEvent(_ record: EventRecord) async throws {
        var body: [String: Any] = [
            "contact": record.contactID,
            "os": "ios",
            "message_hash": record.messageHash,
            "event": record.event.rawValue,
        ]
        if let mailingID = record.mailingID {
            body["mailing_id"] = mailingID
        }
        try await post(path: "event", body: body, confirmation: .successStatus)
    }

    func makeRequest(path: String, body: [String: Any]) throws -> URLRequest {
        let url = credentials.baseURL
            .appending(path: "push/apps")
            .appending(path: credentials.appID)
            .appending(path: path)

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(credentials.sdkKey, forHTTPHeaderField: Self.sdkKeyHeader)
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    /// How a 2xx response proves the request was accepted.
    private enum Confirmation {
        /// api-v3 (token route) answers 202 with `{"success": true}`.
        case successFlag
        /// reactivity-api (event route, behind the same host) answers `200 "OK"`. Any 2xx counts,
        /// unless the body explicitly says `{"success": false}`.
        case successStatus
    }

    private func post(path: String, body: [String: Any], confirmation: Confirmation) async throws {
        let request = try makeRequest(path: path, body: body)

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as EgoiPushError {
            throw error
        } catch {
            throw EgoiPushError.network(error.localizedDescription)
        }

        guard (200..<300).contains(response.statusCode) else {
            throw EgoiPushError.http(statusCode: response.statusCode)
        }
        let json = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any]
        let success = json?["success"] as? Bool
        switch confirmation {
        case .successFlag:
            guard success == true else { throw EgoiPushError.rejected }
        case .successStatus:
            guard success != false else { throw EgoiPushError.rejected }
        }
    }
}
