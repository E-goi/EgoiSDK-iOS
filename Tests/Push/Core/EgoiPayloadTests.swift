import Foundation
import Testing

@testable import EgoiPushCore

@Suite("Payload parsing")
struct EgoiPayloadTests {
    @Test func parsesStringPayloadWithActions() throws {
        let message = try #require(EgoiPayload.message(from: Fixture.userInfo("egoi-actions")))

        #expect(message.hash == "abc123hash")
        #expect(message.title == "Summer sale")
        #expect(message.body == "Up to 50% off")
        #expect(message.imageURL == URL(string: "https://cdn.example.com/campaign.png"))
        #expect(message.mailingID == 4521)
        #expect(message.listID == 7)
        #expect(message.contactID == "9f8e7d6c")
        #expect(message.accountID == 1001)
        #expect(message.applicationID == "app-55")
        #expect(message.messageID == 88)
        #expect(
            message.action
                == EgoiAction(kind: .url, title: "See offers", cancelTitle: "Not now", url: URL(string: "https://shop.example.com/sale")!))
        // latitude/longitude/radius = "0" means "not a geopush".
        #expect(message.geo == nil)
    }

    @Test func acceptsNumbersAndActionDictionary() throws {
        let message = try #require(EgoiPayload.message(from: Fixture.userInfo("egoi-numbers")))

        #expect(message.mailingID == 4521)
        #expect(message.contactID == "123456")
        // Title only in `alert`.
        #expect(message.title == "Order shipped")
        #expect(message.action?.kind == .deepLink)
        #expect(message.action?.url == URL(string: "myshop://orders/42"))
    }

    @Test func parsesGeopush() throws {
        let message = try #require(EgoiPayload.message(from: Fixture.userInfo("egoi-geo")))
        let geo = try #require(message.geo)

        #expect(geo.latitude == 41.1579)
        #expect(geo.longitude == -8.6291)
        #expect(geo.radius == 150)
        #expect(geo.lifetime == 3600)  // 3 600 000 ms
        #expect(geo.timeWindow == TimeWindow(startMinute: 9 * 60, endMinute: 18 * 60 + 30))
    }

    @Test func malformedFieldsBecomeAbsentInsteadOfCrashing() throws {
        let message = try #require(EgoiPayload.message(from: Fixture.userInfo("egoi-malformed")))

        #expect(message.hash == "bad000hash")
        #expect(message.mailingID == nil)
        #expect(message.listID == nil)
        #expect(message.contactID == nil)
        #expect(message.action == nil)
        #expect(message.geo == nil)
    }

    @Test func ignoresOtherProviders() throws {
        #expect(EgoiPayload.message(from: try Fixture.userInfo("other-provider")) == nil)
        #expect(EgoiPayload.message(from: [:]) == nil)
        #expect(EgoiPayload.message(from: ["aps": "not a dictionary"]) == nil)
        #expect(EgoiPayload.message(from: ["aps": ["message-hash": ""]]) == nil)
        #expect(EgoiPayload.message(from: ["aps": ["message-hash": NSNull()]]) == nil)
    }

    @Test func geoWithoutValidTimeWindowHasNoWindow() {
        let aps: [AnyHashable: Any] = [
            "message-hash": "h", "latitude": "41.1", "longitude": "-8.6", "radius": "100",
            "time-start": "09:00", "time-end": "",
        ]
        let message = EgoiPayload.message(from: ["aps": aps])
        #expect(message?.geo != nil)
        #expect(message?.geo?.timeWindow == nil)
        #expect(message?.geo?.lifetime == nil)
    }

    @Test func actionNeedsTitleCancelAndURL() {
        #expect(EgoiPayload.action(from: #"{"type":"url","text":"Go","url":"","text-cancel":"No"}"#) == nil)
        #expect(EgoiPayload.action(from: #"{"type":"url","text":"","url":"https://a.b","text-cancel":"No"}"#) == nil)
        #expect(EgoiPayload.action(from: #"{"type":"url","text":"Go","url":"https://a.b"}"#) == nil)
        #expect(EgoiPayload.action(from: 42) == nil)
        #expect(EgoiPayload.action(from: #"{"type":"DeepLink","text":"Go","url":"app://x","text-cancel":"No"}"#)?.kind == .deepLink)
        #expect(EgoiPayload.action(from: #"{"text":"Go","url":"https://a.b","text-cancel":"No"}"#)?.kind == .url)
    }

    @Test func localNotificationRoundTrip() throws {
        let original = try #require(EgoiPayload.message(from: Fixture.userInfo("egoi-geo")))
        let userInfo = EgoiPayload.userInfo(for: original)
        #expect(EgoiPayload.message(from: userInfo) == original)
    }

    @Test func detectsFirebaseImage() {
        #expect(EgoiPayload.hasFirebaseImage(["fcm_options": ["image": "https://a.b/i.png"]]))
        #expect(!EgoiPayload.hasFirebaseImage(["fcm_options": ["image": ""]]))
        #expect(!EgoiPayload.hasFirebaseImage([:]))
    }
}
