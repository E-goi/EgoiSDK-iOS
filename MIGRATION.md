# Migrating from EgoiPushLibrary 2.x

EgoiPushKit is a new package. It does everything EgoiPushLibrary did, but the integration changed. Plan about an hour.

## Before you start

1. **Get a push SDK key** from your E-goi push app settings. EgoiPushKit doesn't accept the account API key.
2. **Rotate the account API key** you used with EgoiPushLibrary: it shipped inside your app, so treat it as exposed.
3. Raise your deployment target to **iOS 17**.

## Steps

1. Remove `pod 'EgoiPushLibrary'` from the Podfile and run `pod install`.
2. Add the package `https://github.com/E-goi/EgoiPushKit-iOS`: `EgoiPushKit` to the app, `EgoiPushKitExtension` to the extension.
3. Create your own App Group (for example `group.com.yourcompany.app`) and add it to both targets. Remove `group.com.egoiapp.sdk`.
4. Change the app delegate back to `UIResponder, UIApplicationDelegate` (it no longer extends `EgoiAppDelegate`) and apply the API table below.
5. Replace the code you copied into `NotificationService.swift` with:

   ```swift
   import EgoiPushKitExtension

   final class NotificationService: EgoiNotificationService {
       override var appGroup: String { "group.com.yourcompany.app" }
   }
   ```

6. If you subclassed `EgoiSceneDelegate`, go back to `UIResponder, UIWindowSceneDelegate`.
7. Remove the badge code from `applicationDidBecomeActive` (BB-23403). Use `badgePolicy` instead.

## API changes

| EgoiPushLibrary 2.x | EgoiPushKit 1.x |
|---|---|
| `class AppDelegate: EgoiAppDelegate` | `class AppDelegate: UIResponder, UIApplicationDelegate` with `integration: .automatic` (default) |
| `class AppDelegate: EgoiAppDelegateViewOnly` | `integration: .manual`, then forward `presentationOptions(for:)` and `handle(_:)` |
| `EgoiSceneDelegate` | not needed |
| `EgoiPushLibrary.shared.config(appId:apiKey:geoEnabled:dialogCallBack:deepLinkCallBack:)` | `try EgoiPush.configure(.init(appID:sdkKey:appGroup:geoPushEnabled:))` + `EgoiPush.shared.delegate` |
| `dialogCallBack` | `EgoiPushDelegate.egoiPush(_:shouldPresentDialogFor:)` returning `false` |
| `deepLinkCallBack` | `EgoiPushDelegate.egoiPush(_:didReceiveDeepLink:message:)` |
| `addFCMToken(token:)` | automatic: the SDK reads the token from Firebase |
| `sendToken(field:value:callback:)` | `try await identify(field:value:)` |
| `requestNotificationsPermission()` (also called automatically at start) | `try await requestNotificationAuthorization()`: only when you call it |
| `requestForegroundLocationAccess()` | `await location.requestWhenInUseAuthorization()` |
| `requestBackgroundLocationAccess()` | `await location.requestAlwaysAuthorization()` |
| `processNotification(_:callback:)` | `await didReceiveRemoteNotification(_:)` (returns `nil` for other pushes) |
| `handleNotificationInteraction(response:userNotificationCenter:completionHandler:)` | `await handle(_:)` (manual mode) |
| `registerEvent(_ event: String, message:)` | `try await track(_ event: EgoiEvent, for:)` |
| `EGoiMessage` (`message.data.messageHash`, `message.notification.title`…) | `EgoiMessage` (`message.hash`, `message.title`, `message.action`, `message.geo`…) |
| `EventType.OPEN / CLOSE / RECEIVED` | `EgoiEvent.opened / .canceled / .received` |

## Behaviour changes

- **Other pushes are untouched.** Notifications that aren't from E-goi go to your own notification delegate, and taps on them no longer crash the app.
- **No automatic permission prompt.** Ask when it suits your onboarding.
- **Events are queued.** Events reach E-goi even if the device is offline at the time.
- **Geopush survives restarts.** Pending geopushes are stored and expire at an absolute time.
- **Badge.** The badge is reset when an E-goi notification is opened (`badgePolicy: .resetOnOpen`). Use `.decrementOnOpen` or `.none` to change that.
- **Buttons.** Action identifiers are now `egoi.confirm` and `egoi.close`. The old `confirm` and `close` are still understood, so notifications already on devices keep working.
