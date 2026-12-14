# Getting started

Add the package, set up the capabilities and start the SDK.

## Requirements

- iOS 17 or later, Xcode 16 or later.
- A Firebase project with Cloud Messaging and your APNs key uploaded.
- An E-goi push app. From its settings you need the **App ID** and the **push SDK key**.

## Add the package

In Xcode, choose **File → Add Package Dependencies…** and enter
`https://github.com/E-goi/EgoiSDK-iOS`. From the Push module, add:

- `EgoiPushKit` to the app target;
- `EgoiPushKitExtension` to the Notification Service Extension target (see <doc:NotificationServiceExtension>).

## Capabilities

In **Signing & Capabilities** of the app target, add:

- **Push Notifications**;
- **Background Modes → Remote notifications**;
- **App Groups**, with a group such as `group.com.yourcompany.app`. Add the same group to the extension.

The App Group lets the app and the extension share the SDK settings, pending events and badge count.

## Start the SDK

Call ``EgoiPush/configure(_:)`` in `application(_:didFinishLaunchingWithOptions:)`, after `FirebaseApp.configure()`. Starting it there means a tap that launched the app is still handled.

```swift
try EgoiPush.configure(.init(
    appID: "your-app-id",
    sdkKey: "your-push-sdk-key",
    appGroup: "group.com.yourcompany.app"
))
EgoiPush.shared.delegate = self
```

SwiftUI apps do this in an app delegate attached with `@UIApplicationDelegateAdaptor`.

Forward remote notifications. This is the only call every app needs:

```swift
func application(_ application: UIApplication,
                 didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
    await EgoiPush.shared.didReceiveRemoteNotification(userInfo) ?? .noData
}
```

## Pass the APNs token to Firebase

SwiftUI apps (`@UIApplicationDelegateAdaptor`) and apps with Firebase swizzling disabled must hand the APNs token to Firebase themselves. Without it, Firebase logs "No APNS token specified" and never creates an FCM token, so the device isn't registered:

```swift
func application(_ application: UIApplication,
                 didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Messaging.messaging().apnsToken = deviceToken
}
```

## Ask for permission

The SDK never asks for permissions on its own. Call this when it makes sense in your app:

```swift
try await EgoiPush.shared.requestNotificationAuthorization()
```

## Link the device to a contact

By default the device is registered without a contact. To link it to a contact in your E-goi list, pass a list field and its value:

```swift
try await EgoiPush.shared.identify(field: "email", value: user.email)
```

If Firebase has no token yet, this throws `missingToken`. The SDK keeps the identity and sends it as soon as the token arrives.
