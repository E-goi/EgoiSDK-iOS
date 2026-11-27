import Foundation
import Testing

@testable import EgoiPushCore

@Suite("API client")
struct EgoiAPIClientTests {
    @Test func registerTokenRequestShape() async throws {
        let transport = MockTransport()
        let client = EgoiAPIClient(credentials: .test, transport: transport, userAgent: "EgoiPushKit/test")

        try await client.registerToken("fcm-token", identity: ContactIdentity(field: "email", value: "a@b.com"))

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.example.com/push/apps/app-1/token")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: EgoiAPIClient.sdkKeyHeader) == "sdk-key-secret")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "EgoiPushKit/test")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        // The account API key header must never be sent.
        #expect(request.value(forHTTPHeaderField: "ApiKey") == nil)

        let body = request.jsonBody
        #expect(body["token"] as? String == "fcm-token")
        #expect(body["os"] as? String == "ios")
        let twoSteps = try #require(body["two_steps_data"] as? [String: String])
        #expect(twoSteps == ["field": "email", "value": "a@b.com"])
    }

    @Test func registerWithoutIdentityOmitsTwoStepsData() async throws {
        let transport = MockTransport()
        try await EgoiAPIClient(credentials: .test, transport: transport).registerToken("t", identity: nil)
        #expect(transport.requests.first?.jsonBody["two_steps_data"] == nil)
    }

    @Test func eventRequestShape() async throws {
        let transport = MockTransport()
        let client = EgoiAPIClient(credentials: .test, transport: transport)
        let record = try EventRecord(event: .opened, message: .sample())

        try await client.sendEvent(record)

        let request = try #require(transport.requests.first)
        #expect(request.url?.path == "/push/apps/app-1/event")
        let body = request.jsonBody
        #expect(body["contact"] as? String == "contact-1")
        #expect(body["message_hash"] as? String == "hash-1")
        #expect(body["mailing_id"] as? Int == 10)
        #expect(body["event"] as? String == "open")
        #expect(body["os"] as? String == "ios")
    }

    @Test func mapsResponses() async {
        let transport = MockTransport([
            .status(202, json: #"{"success":false}"#),
            .status(500),
            .status(401),
            .failure(.notConnectedToInternet),
            .status(200, json: "not json"),
        ])
        let client = EgoiAPIClient(credentials: .test, transport: transport)

        await #expect(throws: EgoiPushError.rejected) { try await client.registerToken("t", identity: nil) }
        await #expect(throws: EgoiPushError.http(statusCode: 500)) { try await client.registerToken("t", identity: nil) }
        await #expect(throws: EgoiPushError.http(statusCode: 401)) { try await client.registerToken("t", identity: nil) }
        do {
            try await client.registerToken("t", identity: nil)
            Issue.record("expected a network error")
        } catch let error as EgoiPushError {
            #expect(error.isRetryable)
        } catch {
            Issue.record("unexpected \(error)")
        }
        await #expect(throws: EgoiPushError.rejected) { try await client.registerToken("t", identity: nil) }
    }

    @Test func retryableErrors() {
        #expect(EgoiPushError.network("x").isRetryable)
        #expect(EgoiPushError.http(statusCode: 503).isRetryable)
        #expect(EgoiPushError.http(statusCode: 429).isRetryable)
        #expect(!EgoiPushError.http(statusCode: 400).isRetryable)
        #expect(!EgoiPushError.http(statusCode: 401).isRetryable)
        #expect(!EgoiPushError.rejected.isRetryable)
    }

    @Test func eventNeedsContact() {
        #expect(throws: EgoiPushError.missingContact) { try EventRecord(event: .received, message: .sample(contactID: nil)) }
        #expect(throws: EgoiPushError.missingContact) { try EventRecord(event: .received, message: .sample(contactID: "")) }
    }

    /// The event route is served by reactivity-api, which answers `200 "OK"` (a JSON string), not
    /// `{"success": true}`. Treating that as a rejection would drop every event.
    @Test(arguments: [
        MockTransport.Reply.status(200, json: #""OK""#),
        .status(200, json: "OK"),
        .status(200, json: ""),
        .status(202),
    ])
    func eventAcceptsAnySuccessStatus(_ reply: MockTransport.Reply) async throws {
        let client = EgoiAPIClient(credentials: .test, transport: MockTransport([reply]))
        try await client.sendEvent(try EventRecord(event: .received, message: .sample()))
    }

    @Test func eventRejectedWhenBodySaysSo() async throws {
        let client = EgoiAPIClient(credentials: .test, transport: MockTransport([.status(200, json: #"{"success":false}"#)]))
        let record = try EventRecord(event: .opened, message: .sample())
        await #expect(throws: EgoiPushError.rejected) { try await client.sendEvent(record) }
    }

    @Test func tokenStillNeedsSuccessFlag() async {
        let client = EgoiAPIClient(credentials: .test, transport: MockTransport([.status(200, json: #""OK""#)]))
        await #expect(throws: EgoiPushError.rejected) { try await client.registerToken("t", identity: nil) }
    }

    @Test func reactivityResponseEmptiesTheOutbox() async throws {
        let transport = MockTransport([.status(200, json: #""OK""#)])
        let client = EgoiAPIClient(credentials: .test, transport: transport)
        let outbox = EventOutbox(directory: temporaryDirectory()) { client }
        await outbox.enqueue(try EventRecord(event: .received, message: .sample()))

        #expect(await outbox.flush() == 0)
        #expect(transport.requests.count == 1)
    }
}
