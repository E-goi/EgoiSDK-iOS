# ``EgoiPushKit``

Receive E-goi push campaigns in your iOS app: rich notifications with images and buttons, in-app dialogs, deep links, delivery and open tracking, and geopush.

## Overview

EgoiPushKit registers the device's Firebase token in your E-goi push app, shows E-goi notifications, and reports what users do with them. A companion library, `EgoiPushKitExtension`, runs in your Notification Service Extension to add images and buttons and to report deliveries.

```swift
import EgoiPushKit
import FirebaseCore

func application(_ application: UIApplication,
                 didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    FirebaseApp.configure()
    try? EgoiPush.configure(.init(
        appID: "your-app-id",
        sdkKey: "your-push-sdk-key",
        appGroup: "group.com.yourcompany.app"
    ))
    EgoiPush.shared.delegate = self
    return true
}
```

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:NotificationServiceExtension>
- ``EgoiPush``
- ``EgoiPush/Configuration``

### Handling notifications

- <doc:IntegrationModes>
- ``EgoiPushDelegate``

### Geopush

- <doc:Geopush>
- ``LocationPermissions``

### Security

- <doc:Security>
