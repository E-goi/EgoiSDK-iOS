import Foundation
import Testing

@testable import EgoiPushCore
@testable import EgoiPushKit

@MainActor
@Suite("Token registration")
struct TokenRegistrarTests {
    let transport = KitMockTransport()
    let store = SharedStore(backing: InMemoryStore())
    let tokens = TokenSource()

    private func makeRegistrar(appID: String = "app-1") -> TokenRegistrar {
        let tokens = tokens
        return TokenRegistrar(
            appID: appID,
            store: store,
            client: makeClient(transport),
            retryDelays: [],
            tokenProvider: { tokens.token }
        )
    }

    @Test func registersNewTokenOnce() async {
        tokens.token = "token-A"
        let registrar = makeRegistrar()

        await registrar.refreshToken()
        await registrar.refreshToken()

        #expect(transport.requests.count == 1)
        #expect(transport.requests.first?.body["token"] as? String == "token-A")
        #expect(registrar.isSynced)
    }

    @Test func tokenChangeRegistersAgain() async {
        tokens.token = "token-A"
        let registrar = makeRegistrar()
        await registrar.refreshToken()

        tokens.token = "token-B"
        await registrar.refreshToken()

        #expect(transport.requests.map { $0.body["token"] as? String } == ["token-A", "token-B"])
    }

    @Test func identitySentWithTokenAndKeptAfterwards() async throws {
        tokens.token = "token-A"
        let registrar = makeRegistrar()

        try await registrar.identify(ContactIdentity(field: "email", value: "a@b.com"))
        tokens.token = "token-B"
        await registrar.refreshToken()

        let bodies = transport.requests.map(\.body)
        #expect(bodies.count == 2)
        #expect((bodies[1]["two_steps_data"] as? [String: String])?["value"] == "a@b.com")
    }

    @Test func identifyWithoutTokenThrowsAndSendsLater() async {
        let registrar = makeRegistrar()

        await #expect(throws: EgoiPushError.missingToken) {
            try await registrar.identify(ContactIdentity(field: "email", value: "a@b.com"))
        }
        #expect(transport.requests.isEmpty)

        tokens.token = "token-A"
        await registrar.refreshToken()
        #expect((transport.requests.first?.body["two_steps_data"] as? [String: String])?["field"] == "email")
    }

    @Test func failedRegistrationIsRetriedLater() async {
        tokens.token = "token-A"
        transport.enqueue(503)
        let registrar = makeRegistrar()

        await registrar.refreshToken()
        #expect(!registrar.isSynced)

        await registrar.syncInBackground()
        #expect(registrar.isSynced)
        #expect(transport.requests.count == 2)
    }

    @Test func registerNowThrowsServerErrors() async {
        tokens.token = "token-A"
        transport.enqueue(401)
        let registrar = makeRegistrar()

        await #expect(throws: EgoiPushError.http(statusCode: 401)) { try await registrar.registerNow() }
    }

    @Test func differentAppRegistersAgain() async {
        tokens.token = "token-A"
        await makeRegistrar(appID: "app-1").refreshToken()
        await makeRegistrar(appID: "app-2").refreshToken()

        #expect(transport.requests.count == 2)
    }

    @Test func stateDoesNotStoreSecretsInPlainFingerprint() {
        let state = TokenState(token: "token-A", identity: ContactIdentity(field: "email", value: "a@b.com"))
        let fingerprint = state.fingerprint(appID: "app-1") ?? ""
        #expect(fingerprint.count == 64)
        #expect(!fingerprint.contains("a@b.com"))
    }
}

@MainActor
final class TokenSource {
    var token: String?
}
