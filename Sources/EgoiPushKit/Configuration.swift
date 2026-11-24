import Foundation
import UserNotifications

extension EgoiPush {
    /// Settings passed to ``EgoiPush/configure(_:)``.
    public struct Configuration: Sendable, Equatable {
        /// How the SDK plugs into `UNUserNotificationCenter`.
        public enum Integration: Sendable, Equatable {
            /// The SDK becomes the notification center delegate. Notifications that aren't from
            /// E-goi are forwarded to the delegate your app had set before calling `configure`.
            case automatic
            /// Your app keeps its own delegate and forwards calls to
            /// ``EgoiPush/presentationOptions(for:)`` and ``EgoiPush/handle(_:)``.
            case manual
        }

        /// What happens to the app icon badge when the user opens an E-goi notification.
        public enum BadgePolicy: Sendable, Equatable {
            case none
            case resetOnOpen
            case decrementOnOpen
        }

        /// Which E-goi API the SDK talks to.
        public enum Server: Sendable, Equatable {
            case production
            /// For staging or QA. Must be https (http is allowed for `localhost` only).
            case custom(URL)

            var url: URL {
                switch self {
                case .production: return EgoiAPIClient.productionURL
                case .custom(let url): return url
                }
            }
        }

        /// ID of the push app in E-goi.
        public var appID: String
        /// Push-scoped SDK key of the push app (E-goi → Push → App settings).
        ///
        /// It can only register devices and events for this app. Never use your account API key here:
        /// anything shipped in an app can be extracted.
        public var sdkKey: String
        /// App Group shared by the app and its Notification Service Extension (for example
        /// `group.com.yourcompany.app`). Both targets need it in their entitlements.
        public var appGroup: String
        public var integration: Integration
        /// Enables geopush. When `false`, the SDK never uses Core Location.
        public var geoPushEnabled: Bool
        public var badgePolicy: BadgePolicy
        public var server: Server
        /// How E-goi notifications are shown while the app is in the foreground.
        public var foregroundPresentation: UNNotificationPresentationOptions
        public var logLevel: LogLevel

        public init(
            appID: String,
            sdkKey: String,
            appGroup: String,
            integration: Integration = .automatic,
            geoPushEnabled: Bool = true,
            badgePolicy: BadgePolicy = .resetOnOpen,
            server: Server = .production,
            foregroundPresentation: UNNotificationPresentationOptions = [.banner, .list, .sound, .badge],
            logLevel: LogLevel = .error
        ) {
            self.appID = appID
            self.sdkKey = sdkKey
            self.appGroup = appGroup
            self.integration = integration
            self.geoPushEnabled = geoPushEnabled
            self.badgePolicy = badgePolicy
            self.server = server
            self.foregroundPresentation = foregroundPresentation
            self.logLevel = logLevel
        }

        func validate() throws {
            func fail(_ reason: String) -> EgoiPushError { .invalidConfiguration(reason) }

            guard !appID.trimmingCharacters(in: .whitespaces).isEmpty else { throw fail("appID is empty") }
            guard !sdkKey.trimmingCharacters(in: .whitespaces).isEmpty else { throw fail("sdkKey is empty") }
            guard appGroup.hasPrefix("group."), appGroup.count > "group.".count else {
                throw fail("appGroup must be an App Group identifier such as 'group.com.yourcompany.app'")
            }
            if case .custom(let url) = server {
                let scheme = url.scheme?.lowercased()
                let isLocalhost = url.host == "localhost" || url.host == "127.0.0.1"
                guard scheme == "https" || (scheme == "http" && isLocalhost) else {
                    throw fail("server URL must use https")
                }
            }
        }
    }
}
