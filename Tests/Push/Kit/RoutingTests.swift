import Foundation
import Testing
import UserNotifications

@testable import EgoiPushCore
@testable import EgoiPushKit

@MainActor
@Suite("Notification routing")
struct RoutingTests {
    let action = EgoiAction(kind: .url, title: "Open", cancelTitle: "Close", url: URL(string: "https://e-goi.com")!)

    @Test func mapsActionIdentifiers() {
        #expect(NotificationInteraction(actionIdentifier: UNNotificationDefaultActionIdentifier) == .tap)
        #expect(NotificationInteraction(actionIdentifier: "egoi.confirm") == .confirm)
        #expect(NotificationInteraction(actionIdentifier: "confirm") == .confirm)
        #expect(NotificationInteraction(actionIdentifier: "egoi.close") == .cancel)
        #expect(NotificationInteraction(actionIdentifier: "close") == .cancel)
        #expect(NotificationInteraction(actionIdentifier: UNNotificationDismissActionIdentifier) == .cancel)
        #expect(NotificationInteraction(actionIdentifier: "something") == .other("something"))
    }

    @Test func tapWithActionShowsDialog() async {
        let log = CallLog()
        await makeRouter(log).handle(.tap, message: EgoiMessage(hash: "h", action: action))
        #expect(log.calls == ["dialog", "cleanUp"])
    }

    @Test func tapWithoutActionReportsOpen() async {
        let log = CallLog()
        await makeRouter(log).handle(.tap, message: EgoiMessage(hash: "h"))
        #expect(log.calls == ["track:open", "didOpen", "cleanUp"])
    }

    @Test func confirmPerformsAction() async {
        let log = CallLog()
        await makeRouter(log).handle(.confirm, message: EgoiMessage(hash: "h", action: action))
        #expect(log.calls == ["perform", "cleanUp"])
    }

    @Test func cancelReportsCanceled() async {
        let log = CallLog()
        await makeRouter(log).handle(.cancel, message: EgoiMessage(hash: "h", action: action))
        #expect(log.calls == ["track:canceled", "cleanUp"])
    }

    @Test func webActionsOnlyOpenWebLinks() {
        var opened: [URL] = []
        let router = ActionRouter(deepLinkHandler: { _, _ in false }, openURL: { opened.append($0) })
        let message = EgoiMessage(hash: "h")

        router.perform(EgoiAction(kind: .url, title: "a", cancelTitle: "b", url: URL(string: "https://e-goi.com")!), for: message)
        router.perform(EgoiAction(kind: .url, title: "a", cancelTitle: "b", url: URL(string: "tel:123")!), for: message)
        router.perform(EgoiAction(kind: .url, title: "a", cancelTitle: "b", url: URL(string: "javascript:alert(1)")!), for: message)

        #expect(opened == [URL(string: "https://e-goi.com")!])
    }

    @Test func deepLinkGoesToAppFirst() {
        var opened: [URL] = []
        var handled: [URL] = []
        let deepLink = EgoiAction(kind: .deepLink, title: "a", cancelTitle: "b", url: URL(string: "myshop://orders/1")!)

        ActionRouter(
            deepLinkHandler: { url, _ in
                handled.append(url); return true
            }, openURL: { opened.append($0) }
        )
        .perform(deepLink, for: EgoiMessage(hash: "h"))
        #expect(handled == [deepLink.url])
        #expect(opened.isEmpty)

        // Without an app handler, the system opens it only because the app registered "myshop".
        ActionRouter(deepLinkHandler: { _, _ in false }, appSchemes: ["MyShop"], openURL: { opened.append($0) })
            .perform(deepLink, for: EgoiMessage(hash: "h"))
        #expect(opened == [deepLink.url])
    }

    @Test(arguments: [
        "tel:+351900000000", "sms:+351900000000", "facetime:someone@example.com",
        "itms-services://?action=download-manifest&url=https://evil.example/app.plist",
        "otherapp://path", "javascript:alert(1)", "file:///etc/passwd",
    ])
    func unhandledDeepLinkNeverOpensForeignSchemes(_ link: String) throws {
        var opened: [URL] = []
        let url = try #require(URL(string: link))
        let router = ActionRouter(deepLinkHandler: { _, _ in false }, appSchemes: ["myshop"], openURL: { opened.append($0) })

        router.perform(EgoiAction(kind: .deepLink, title: "a", cancelTitle: "b", url: url), for: EgoiMessage(hash: "h"))

        #expect(opened.isEmpty)
    }

    @Test func unhandledWebDeepLinkOpens() throws {
        var opened: [URL] = []
        let url = try #require(URL(string: "https://www.e-goi.com/promo"))
        ActionRouter(deepLinkHandler: { _, _ in false }, appSchemes: [], openURL: { opened.append($0) })
            .perform(EgoiAction(kind: .deepLink, title: "a", cancelTitle: "b", url: url), for: EgoiMessage(hash: "h"))
        #expect(opened == [url])
    }

    @Test func readsRegisteredSchemesFromInfoPlist() {
        // The test bundle registers no URL types.
        #expect(ActionRouter.registeredSchemes(bundle: Bundle(for: BundleToken.self)).isEmpty)
    }

    @Test func badgePolicies() async {
        let store = SharedStore(backing: InMemoryStore())
        let recorder = BadgeRecorder()

        let reset = BadgeManager(policy: .resetOnOpen, store: store) { value in await recorder.record(value) }
        #expect(reset.nextValueForLocalNotification() == 1)
        #expect(reset.nextValueForLocalNotification() == 2)
        await reset.didOpenNotification()
        #expect(reset.count == 0)

        store.set(3, for: .badgeCount)
        let decrement = BadgeManager(policy: .decrementOnOpen, store: store) { value in await recorder.record(value) }
        await decrement.didOpenNotification()
        #expect(decrement.count == 2)

        let none = BadgeManager(policy: .none, store: store) { value in await recorder.record(value) }
        #expect(none.nextValueForLocalNotification() == nil)
        await none.didOpenNotification()

        #expect(await recorder.values == [0, 2])
    }

    private func makeRouter(_ log: CallLog) -> NotificationRouter {
        NotificationRouter(
            handlers: .init(
                showDialog: { _ in log.calls.append("dialog") },
                performAction: { _ in log.calls.append("perform") },
                track: { event, _ in log.calls.append("track:\(event.rawValue)") },
                didOpen: { _ in log.calls.append("didOpen") },
                cleanUp: { _ in log.calls.append("cleanUp") }
            ))
    }
}

@MainActor
final class CallLog {
    var calls: [String] = []
}

actor BadgeRecorder {
    private(set) var values: [Int] = []
    func record(_ value: Int) { values.append(value) }
}

private final class BundleToken {}
