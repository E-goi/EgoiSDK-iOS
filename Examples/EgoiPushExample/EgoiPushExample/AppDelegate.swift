import EgoiPushKit
import FirebaseCore
import FirebaseMessaging
import UIKit

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let model = ExampleModel()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Firebase provides the token E-goi sends pushes to. Without GoogleService-Info.plist the
        // example still runs, and you can test with `xcrun simctl push` (see README).
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        } else {
            model.log("GoogleService-Info.plist not found: Firebase is off, only simulator pushes will work.")
        }

        do {
            try EgoiPush.configure(.init(
                appID: ExampleSettings.appID,
                sdkKey: ExampleSettings.sdkKey,
                appGroup: ExampleSettings.appGroup,
                integration: .automatic,
                geoPushEnabled: ProcessInfo.processInfo.environment["EGOI_GEOPUSH"] != "off",
                badgePolicy: .resetOnOpen,
                server: ExampleSettings.server,
                logLevel: .debug
            ))
            EgoiPush.shared.delegate = self
            model.log("EgoiPushKit configured for app \(ExampleSettings.appID)")
        } catch {
            model.log("Configuration failed: \(error.localizedDescription)")
        }
        return true
    }

    /// Required with SwiftUI (or whenever Firebase's swizzling is off): Firebase can't intercept this callback
    /// itself, and without the APNs token it refuses to produce an FCM token ("No APNS token specified").
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
        model.log("APNs token received")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Typical causes: missing Push Notifications capability, or running on the simulator without a Firebase setup
        model.log("APNs registration failed: \(error.localizedDescription)")
    }

    /// The one line every app needs: geopush payloads and pending events go through here.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        if let result = await EgoiPush.shared.didReceiveRemoteNotification(userInfo) {
            model.log("E-goi push processed in the background")
            return result
        }
        // Not from E-goi: handle your other pushes here.
        return .noData
    }
}

extension AppDelegate: EgoiPushDelegate {
    func egoiPush(_ push: EgoiPush, shouldPresentDialogFor message: EgoiMessage) -> Bool {
        guard model.useCustomDialog else { return true }
        model.pendingDialog = message
        return false
    }

    func egoiPush(_ push: EgoiPush, didReceiveDeepLink url: URL, message: EgoiMessage) {
        model.lastDeepLink = url
        model.log("Deep link \(url.absoluteString) from \(message.hash)")
    }

    func egoiPush(_ push: EgoiPush, didOpen message: EgoiMessage) {
        model.log("Opened \"\(message.title)\"")
    }

    func egoiPush(_ push: EgoiPush, didFailWith error: EgoiPushError) {
        model.log("Error: \(error.localizedDescription)")
    }
}

/// Values from Config/Secrets.xcconfig, passed through Info.plist.
enum ExampleSettings {
    static var appID: String { value("EgoiAppID") }
    static var sdkKey: String { value("EgoiSDKKey") }
    static var appGroup: String { value("EgoiAppGroup") }

    static var server: EgoiPush.Configuration.Server {
        // The EGOI_SERVER_URL_OVERRIDE environment variable (set in the scheme or at launch) wins, so you can
        // point a run at an unreachable host to test offline behaviour without touching Secrets.xcconfig.
        let override = ProcessInfo.processInfo.environment["EGOI_SERVER_URL_OVERRIDE"] ?? ""
        let custom = override.isEmpty ? value("EgoiServerURL") : override
        guard !custom.isEmpty, let url = URL(string: custom) else { return .production }
        return .custom(url)
    }

    private static func value(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
    }
}
