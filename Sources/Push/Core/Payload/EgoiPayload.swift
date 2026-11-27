import Foundation

/// Reads E-goi messages from notification payloads.
///
/// The E-goi sender puts its fields inside the `aps` dictionary and sends most values as strings
/// (`"mailing-id": "123"`). This reader accepts strings or numbers and treats any missing or
/// malformed field as absent. It never traps: a payload that isn't from E-goi returns `nil`.
package enum EgoiPayload {
    /// Key used in the `userInfo` of local notifications created by the SDK (geopush).
    package static let localMessageKey = "egoi.message"
    /// Key used by SDK 2.x for its local notifications. Still read so pending ones keep working.
    static let legacyLocalKey = "key"

    /// Returns the E-goi message carried by a remote or local notification, or `nil`.
    package static func message(from userInfo: [AnyHashable: Any]) -> EgoiMessage? {
        if let data = userInfo[localMessageKey] as? Data,
            let message = try? JSONDecoder().decode(EgoiMessage.self, from: data)
        {
            return message
        }
        guard let aps = userInfo["aps"] as? [AnyHashable: Any] else { return nil }
        return message(fromAPS: LenientDictionary(aps))
    }

    /// `userInfo` for a local notification that shows `message`.
    package static func userInfo(for message: EgoiMessage) -> [AnyHashable: Any] {
        guard let data = try? JSONEncoder().encode(message) else { return [:] }
        return [localMessageKey: data]
    }

    /// Whether the payload asks Firebase to attach an image (`fcm_options.image`).
    package static func hasFirebaseImage(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let options = userInfo["fcm_options"] as? [AnyHashable: Any] else { return false }
        return LenientDictionary(options).string("image") != nil
    }

    private static func message(fromAPS aps: LenientDictionary) -> EgoiMessage? {
        guard let hash = aps.string("message-hash") else { return nil }

        // Title and body are sent at the top of `aps`; fall back to the standard `alert` dictionary.
        let alert = (aps.raw["alert"] as? [AnyHashable: Any]).map(LenientDictionary.init)

        return EgoiMessage(
            hash: hash,
            title: aps.string("title") ?? alert?.string("title") ?? "",
            body: aps.string("body") ?? alert?.string("body") ?? "",
            imageURL: aps.url("image"),
            mailingID: aps.int("mailing-id"),
            listID: aps.int("list-id"),
            contactID: aps.string("contact-id"),
            accountID: aps.int("account-id"),
            applicationID: aps.string("application-id"),
            messageID: aps.int("message-id"),
            action: action(from: aps.raw["actions"]),
            geo: geo(from: aps)
        )
    }

    /// Actions come as a JSON string: `{"type":"deeplink","text":"Open","url":"…","text-cancel":"Close"}`.
    /// A dictionary is also accepted.
    static func action(from raw: Any?) -> EgoiAction? {
        let dictionary: [AnyHashable: Any]?
        if let text = raw as? String, let data = text.data(using: .utf8) {
            dictionary = (try? JSONSerialization.jsonObject(with: data)) as? [AnyHashable: Any]
        } else {
            dictionary = raw as? [AnyHashable: Any]
        }
        guard let dictionary else { return nil }
        let fields = LenientDictionary(dictionary)

        guard let title = fields.string("text"),
            let cancelTitle = fields.string("text-cancel"),
            let url = fields.url("url")
        else { return nil }

        let kind: EgoiAction.Kind = fields.string("type")?.lowercased() == "deeplink" ? .deepLink : .url
        return EgoiAction(kind: kind, title: title, cancelTitle: cancelTitle, url: url)
    }

    /// A geopush needs a non-zero latitude, longitude and radius, like in SDK 2.x.
    static func geo(from aps: LenientDictionary) -> GeoTrigger? {
        guard let latitude = aps.double("latitude"), latitude != 0, (-90...90).contains(latitude),
            let longitude = aps.double("longitude"), longitude != 0, (-180...180).contains(longitude),
            let radius = aps.double("radius"), radius > 0
        else { return nil }

        // `duration` is sent in milliseconds.
        let lifetime = aps.double("duration").flatMap { $0 > 0 ? $0 / 1000 : nil }

        return GeoTrigger(
            latitude: latitude,
            longitude: longitude,
            radius: radius,
            lifetime: lifetime,
            timeWindow: TimeWindow(start: aps.string("time-start"), end: aps.string("time-end"))
        )
    }
}

/// Typed, forgiving access to a `[AnyHashable: Any]` payload.
struct LenientDictionary {
    let raw: [AnyHashable: Any]

    init(_ raw: [AnyHashable: Any]) { self.raw = raw }

    /// Non-empty string, from a string or a number.
    func string(_ key: String) -> String? {
        switch raw[key] {
        case let value as String:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let value as NSNumber:
            return value.stringValue
        default:
            return nil
        }
    }

    func int(_ key: String) -> Int? {
        if let number = raw[key] as? NSNumber, !(raw[key] is Bool) { return number.intValue }
        return string(key).flatMap { Int($0) ?? Double($0).flatMap { $0.isFinite ? Int(exactly: $0.rounded()) : nil } }
    }

    func double(_ key: String) -> Double? {
        if let number = raw[key] as? NSNumber, !(raw[key] is Bool) { return number.doubleValue }
        return string(key).flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil }
    }

    func url(_ key: String) -> URL? {
        guard let text = string(key), let url = URL(string: text), url.scheme != nil else { return nil }
        return url
    }
}
