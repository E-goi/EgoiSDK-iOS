import Foundation
import Testing

@testable import EgoiPushKit

@Suite("Configuration")
struct ConfigurationTests {
    private func configuration(
        appID: String = "app-1",
        sdkKey: String = "key",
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
        ("", "key", "group.com.example.app"),
        ("  ", "key", "group.com.example.app"),
        ("app", "", "group.com.example.app"),
        ("app", "key", "com.example.app"),
        ("app", "key", "group."),
    ])
    func rejectsMissingValues(appID: String, sdkKey: String, appGroup: String) {
        #expect(throws: EgoiPushError.self) {
            try configuration(appID: appID, sdkKey: sdkKey, appGroup: appGroup).validate()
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
