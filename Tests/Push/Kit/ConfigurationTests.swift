import Foundation
import Testing

@testable import EgoiPushKit

@Suite("Configuration")
struct ConfigurationTests {
    /// A well-formed fake key, built at runtime so no key-like literal sits in the source.
    static let validKey = key(length: 43)

    private func configuration(
        appID: String = "app-1",
        sdkKey: String = ConfigurationTests.validKey,
        appGroup: String = "group.com.example.app",
        server: EgoiPush.Configuration.Server = .production
    ) -> EgoiPush.Configuration {
        EgoiPush.Configuration(appID: appID, sdkKey: sdkKey, appGroup: appGroup, server: server)
    }

    @Test func validConfiguration() throws {
        try configuration().validate()
        try configuration(server: .custom(URL(string: "https://staging.example.com")!)).validate()
        try configuration(server: .custom(URL(string: "http://localhost:8080")!)).validate()
    }

    @Test(arguments: [
        ("", ConfigurationTests.validKey, "group.com.example.app"),
        ("  ", ConfigurationTests.validKey, "group.com.example.app"),
        ("app", "", "group.com.example.app"),
        ("app", ConfigurationTests.validKey, "com.example.app"),
        ("app", ConfigurationTests.validKey, "group."),
    ])
    func rejectsMissingValues(appID: String, sdkKey: String, appGroup: String) {
        #expect(throws: EgoiPushError.self) {
            try configuration(appID: appID, sdkKey: sdkKey, appGroup: appGroup).validate()
        }
    }

    /// Keys that can't be push SDK keys: an account API key, wrong length (52 was seen in the wild), wrong
    /// prefix, stray whitespace, and characters outside base64url.
    static let badKeys: [String] = [
        "key",
        "an-account-api-key-0123456789abcdef0123",
        key(length: 47),
        key(length: 42),
        "egpx_" + String(repeating: "x", count: 43),
        key(length: 42) + " ",
        key(length: 42) + "\n",
        key(length: 42) + "=",
    ]

    static func key(length: Int) -> String {
        "egpk_" + String(repeating: "x", count: length)
    }

    @Test(arguments: ConfigurationTests.badKeys)
    func rejectsAKeyThatIsNotAPushSDKKey(_ key: String) {
        #expect(throws: EgoiPushError.self) { try configuration(sdkKey: key).validate() }
    }

    @Test func theErrorSaysWhatIsWrong() {
        do {
            try configuration(sdkKey: Self.key(length: 47)).validate()
            Issue.record("expected an error")
        } catch let error as EgoiPushError {
            let message = error.errorDescription ?? ""
            #expect(message.contains("52 characters"))
            #expect(message.contains("48"))
            #expect(!message.contains(String(repeating: "x", count: 10)), "the key must not be echoed")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func rejectsInsecureServer() {
        #expect(throws: EgoiPushError.self) {
            try configuration(server: .custom(URL(string: "http://staging.example.com")!)).validate()
        }
    }

    @Test func defaults() {
        let value = configuration()
        #expect(value.integration == .automatic)
        #expect(value.geoPushEnabled)
        #expect(value.badgePolicy == .resetOnOpen)
        #expect(value.server.url == URL(string: "https://api.egoiapp.com"))
        #expect(value.foregroundPresentation == [.banner, .list, .sound, .badge])
    }

    @MainActor
    @Test func methodsBeforeConfigureThrow() async {
        #expect(!EgoiPush.shared.isConfigured)
        await #expect(throws: EgoiPushError.notConfigured) { try await EgoiPush.shared.register() }
        await #expect(throws: EgoiPushError.notConfigured) {
            try await EgoiPush.shared.track(.opened, for: EgoiMessage(hash: "h", contactID: "c"))
        }
        #expect(await EgoiPush.shared.didReceiveRemoteNotification(["aps": ["alert": "x"]]) == nil)
    }
}
