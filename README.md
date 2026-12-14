# E-goi SDK for iOS

One Swift Package with several modules. Add the package once and use only the modules you need.

| Module | What it does | Products |
|---|---|---|
| **Push** | Receive E-goi push campaigns: rich notifications with images and buttons, in-app dialogs, deep links, delivery and open tracking, and geopush. | `EgoiPushKit`, `EgoiPushKitExtension` |

More modules will be added to this package.

## Push

The Push module replaces [EgoiPushLibrary](https://github.com/E-goi/EgoiPushLibraryIOS) (CocoaPods). Moving from it? Read [MIGRATION.md](MIGRATION.md).

### Requirements

- iOS 17+, Xcode 16+, Swift 6
- Firebase Cloud Messaging set up in your app, with your APNs key in the Firebase project
- An E-goi push app: you need its **App ID** and **push SDK key**

### Installation

Swift Package Manager: **File → Add Package Dependencies…** and enter:

```
https://github.com/E-goi/EgoiSDK-iOS
```

| Product | Add it to |
|---|---|
| `EgoiPushKit` | your app target |
| `EgoiPushKitExtension` | your Notification Service Extension target |

### Setup

1. **Capabilities.** On the app target, add Push Notifications, Background Modes → Remote notifications, and App Groups (for example `group.com.yourcompany.app`). Add the same App Group to the extension.

2. **Start the SDK** in your app delegate:

   ```swift
   import EgoiPushKit
   import FirebaseCore

   func application(_ application: UIApplication,
                    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
       FirebaseApp.configure()
       do {
           try EgoiPush.configure(.init(
               appID: "your-app-id",
               sdkKey: "your-push-sdk-key",          // push-scoped key, never your account API key
               appGroup: "group.com.yourcompany.app"
           ))
       } catch {
           print(error.localizedDescription)
       }
       EgoiPush.shared.delegate = self
       return true
   }

   func application(_ application: UIApplication,
                    didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
       await EgoiPush.shared.didReceiveRemoteNotification(userInfo) ?? .noData
   }
   ```

   SwiftUI apps attach that delegate with `@UIApplicationDelegateAdaptor`.

3. **Pass the APNs token to Firebase** if your app uses SwiftUI (`@UIApplicationDelegateAdaptor`) or has Firebase swizzling disabled. Firebase can't intercept the callback itself, and without it no FCM token is created (the log says "No APNS token specified"):

   ```swift
   import FirebaseMessaging

   func application(_ application: UIApplication,
                    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
       Messaging.messaging().apnsToken = deviceToken
   }
   ```

   The SDK registers the device as soon as Firebase produces the token.

4. **Notification Service Extension.** Create one (File → New → Target → Notification Service Extension), add `EgoiPushKitExtension`, and replace the class:

   ```swift
   import EgoiPushKitExtension

   final class NotificationService: EgoiNotificationService {
       override var appGroup: String { "group.com.yourcompany.app" }
   }
   ```

5. **Ask for permission** when it makes sense in your app. The SDK never asks on its own:

   ```swift
   try await EgoiPush.shared.requestNotificationAuthorization()
   ```

6. **Optionally, link the device to a contact** of your E-goi list:

   ```swift
   try await EgoiPush.shared.identify(field: "email", value: user.email)
   ```

### Handling taps

By default the SDK handles E-goi notifications for you and passes everything else to the notification delegate you had already set. Implement `EgoiPushDelegate` to react:

```swift
extension AppDelegate: EgoiPushDelegate {
    func egoiPush(_ push: EgoiPush, didReceiveDeepLink url: URL, message: EgoiMessage) {
        router.open(url)
    }

    // Return false to show your own dialog, then call
    // EgoiPush.shared.performAction(for:) or dismissAction(for:).
    func egoiPush(_ push: EgoiPush, shouldPresentDialogFor message: EgoiMessage) -> Bool { true }
}
```

If you'd rather keep full control of `UNUserNotificationCenter`, use `integration: .manual` and forward `presentationOptions(for:)` and `handle(_:)`. See the documentation.

### Geopush

Ask for location permission, then geopush campaigns are shown when the user enters the campaign's area, even with the app closed:

```swift
await EgoiPush.shared.location.requestWhenInUseAuthorization()
await EgoiPush.shared.location.requestAlwaysAuthorization()
```

Add `NSLocationWhenInUseUsageDescription` and `NSLocationAlwaysAndWhenInUseUsageDescription` to Info.plist. To turn geopush off, pass `geoPushEnabled: false`.

### Security

- Use the **push SDK key** from your push app settings. It can only register devices and events for that app. Never put your E-goi account API key in an app: anything shipped in an app can be extracted.
- The key is kept in the Keychain. Other state stays in your App Group. See the Security article in the documentation.

## Documentation

The DocC catalog lives in `Sources/Push/Kit/EgoiPushKit.docc`. In Xcode, choose **Product → Build Documentation**. It covers setup, the extension, integration modes, geopush and security.

## Example apps

The example apps live in the separate `EgoiSDK-iOS-Examples` repository, to keep this package small. The Push example is a SwiftUI app with a Notification Service Extension and sample payloads you can send to the simulator with `xcrun simctl push`. Clone it next to this repository: it uses this package as a local package.

## Development

```sh
# Unit tests (Swift Testing) on the simulator
xcodebuild test -scheme EgoiSDK-Package -destination 'platform=iOS Simulator,name=iPhone 17'

# Release. main only changes through pull requests, so it takes three steps:
scripts/release.sh bump 1.0.1   # on a branch: sets the version constant and the CHANGELOG
                                # heading; review, commit and open a PR
scripts/release.sh tag 1.0.1    # on main, after the PR is merged: creates the tag
git push origin 1.0.1           # starts the Release workflow: it checks the tag, runs the
                                # tests and creates the GitHub Release
```

## License

MIT. See [LICENSE](LICENSE).
