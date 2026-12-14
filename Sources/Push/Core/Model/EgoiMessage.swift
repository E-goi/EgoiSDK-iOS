import Foundation

/// A push campaign message sent by E-goi.
///
/// The SDK builds it from the notification payload. You receive it in `EgoiPushDelegate` callbacks
/// and can pass it back to the SDK (for example to report an event from your own dialog).
public struct EgoiMessage: Sendable, Codable, Hashable {
    /// Unique identifier of the message in E-goi. Used as the notification identifier.
    public let hash: String
    public let title: String
    public let body: String
    /// Image shown in the notification, if the campaign has one.
    public let imageURL: URL?
    public let mailingID: Int?
    public let listID: Int?
    public let contactID: String?
    public let accountID: Int?
    public let applicationID: String?
    public let messageID: Int?
    /// The call to action defined in the campaign, if any.
    public let action: EgoiAction?
    /// Present when the campaign is a geopush: the notification is shown when the user enters the area.
    public let geo: GeoTrigger?

    public init(
        hash: String,
        title: String = "",
        body: String = "",
        imageURL: URL? = nil,
        mailingID: Int? = nil,
        listID: Int? = nil,
        contactID: String? = nil,
        accountID: Int? = nil,
        applicationID: String? = nil,
        messageID: Int? = nil,
        action: EgoiAction? = nil,
        geo: GeoTrigger? = nil
    ) {
        self.hash = hash
        self.title = title
        self.body = body
        self.imageURL = imageURL
        self.mailingID = mailingID
        self.listID = listID
        self.contactID = contactID
        self.accountID = accountID
        self.applicationID = applicationID
        self.messageID = messageID
        self.action = action
        self.geo = geo
    }
}

/// The call to action of a campaign: a confirm button that opens a link and a cancel button.
public struct EgoiAction: Sendable, Codable, Hashable {
    public enum Kind: Sendable, Codable, Hashable {
        /// A link the app handles itself (`EgoiPushDelegate.egoiPush(_:didReceiveDeepLink:message:)`).
        case deepLink
        /// A web link opened by the system.
        case url
    }

    public let kind: Kind
    /// Title of the confirm button.
    public let title: String
    /// Title of the cancel button.
    public let cancelTitle: String
    public let url: URL

    public init(kind: Kind, title: String, cancelTitle: String, url: URL) {
        self.kind = kind
        self.title = title
        self.cancelTitle = cancelTitle
        self.url = url
    }
}

/// Where and when a geopush should be shown.
public struct GeoTrigger: Sendable, Codable, Hashable {
    public let latitude: Double
    public let longitude: Double
    /// Radius of the area, in meters.
    public let radius: Double
    /// How long the area stays active after the push arrives. `nil` means no limit.
    public let lifetime: TimeInterval?
    /// Time of day in which the notification may be shown. `nil` means any time.
    public let timeWindow: TimeWindow?

    public init(latitude: Double, longitude: Double, radius: Double, lifetime: TimeInterval? = nil, timeWindow: TimeWindow? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.lifetime = lifetime
        self.timeWindow = timeWindow
    }
}

/// Events reported to E-goi for a message.
public enum EgoiEvent: String, Sendable, Codable, CaseIterable {
    /// The notification reached the device (or, for a geopush, was shown).
    case received
    /// The user opened the notification or confirmed its action.
    case opened = "open"
    /// The user dismissed the notification or cancelled its action.
    case canceled
}
