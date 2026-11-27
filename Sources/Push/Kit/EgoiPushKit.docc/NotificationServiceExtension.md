# Notification Service Extension

Show campaign images and buttons, and report deliveries.

## Overview

iOS runs a Notification Service Extension before it shows a push. `EgoiPushKitExtension` uses it to:

- download the campaign image and attach it;
- add the call-to-action buttons;
- report the **received** event to E-goi;
- keep the badge count up to date.

## Set it up

1. In Xcode, choose **File → New → Target… → Notification Service Extension**.
2. Add the `EgoiPushKitExtension` library to the new target.
3. Add the **App Groups** capability with the same group as the app.
4. Replace the generated class:

```swift
import EgoiPushKitExtension

final class NotificationService: EgoiNotificationService {
    override var appGroup: String { "group.com.yourcompany.app" }
}
```

Instead of overriding `appGroup`, you can add an `EgoiPushAppGroup` key with the group to the extension's Info.plist.

## If you already have an extension

Create a `NotificationContentProcessor` for each notification and forward the two calls:

```swift
import EgoiPushKitExtension

final class NotificationService: UNNotificationServiceExtension {
    private var processor: NotificationContentProcessor?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        processor = NotificationContentProcessor(appGroup: "group.com.yourcompany.app")
        processor?.process(request, contentHandler: contentHandler)
    }

    override func serviceExtensionTimeWillExpire() {
        processor?.serviceExtensionTimeWillExpire()
    }
}
```

Pushes that aren't from E-goi pass through unchanged. Firebase still adds its own image when the payload has one.

## Delivery reports

The received event is first saved in the App Group and then sent. If the device is offline or the extension runs out of time, the app sends the event later.
