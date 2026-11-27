# Automatic and manual integration

Choose how the SDK connects to the notification center.

## Automatic (default)

With `integration: .automatic`, the SDK becomes the `UNUserNotificationCenter` delegate. It handles E-goi notifications and forwards every other notification to the delegate your app had set before calling ``EgoiPush/configure(_:)``. Other push SDKs and your own local notifications keep working.

Set your own notification center delegate **before** calling `configure`. If you set it afterwards, it replaces the SDK's: switch to manual mode in that case.

## Manual

With `integration: .manual`, your app keeps its own delegate and forwards the two calls. Each one tells you whether the notification was from E-goi:

```swift
func userNotificationCenter(_ center: UNUserNotificationCenter,
                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    if let options = EgoiPush.shared.presentationOptions(for: notification) {
        return options
    }
    return [.banner, .sound] // your own notifications
}

func userNotificationCenter(_ center: UNUserNotificationCenter,
                            didReceive response: UNNotificationResponse) async {
    if await EgoiPush.shared.handle(response) { return }
    // your own notifications
}
```

## What happens on a tap

| Notification | Tap | Confirm button | Cancel button or dismiss |
|---|---|---|---|
| With a call to action | Shows the dialog | Reports *open*, opens the link | Reports *canceled* |
| Without a call to action | Reports *open*, calls `didOpen` | — | Reports *canceled* |

## Your own dialog

Return `false` from ``EgoiPushDelegate/egoiPush(_:shouldPresentDialogFor:)`` and show your own UI. When the user decides, call ``EgoiPush/performAction(for:)`` or ``EgoiPush/dismissAction(for:)`` so E-goi gets the event.

## Deep links

Actions of type deeplink call ``EgoiPushDelegate/egoiPush(_:didReceiveDeepLink:message:)``. If no delegate is set, the SDK opens the link only when its scheme is one your app registered (`CFBundleURLTypes`) or `http`/`https`; any other scheme (`tel:`, `sms:`, other apps…) is ignored. Web actions only open `http` and `https` links.
