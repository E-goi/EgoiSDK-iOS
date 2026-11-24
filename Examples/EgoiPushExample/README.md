# EgoiPushExample

SwiftUI app with a Notification Service Extension that uses EgoiPushKit from this repository (local package).

## Run in the simulator (no Firebase needed)

1. Open `EgoiPushExample.xcodeproj` and run the **EgoiPushExample** scheme on an iOS 17+ simulator.
2. Tap **Allow notifications** and accept the prompt.
3. Send a sample push:

   ```sh
   cd Examples/EgoiPushExample
   xcrun simctl push booted com.egoiapp.pushkit.example Payloads/action-url.apns
   ```

| Payload | What to check |
|---|---|
| `plain.apns` | Banner in the foreground; tap logs "Opened" |
| `action-url.apns` | Long-press shows two buttons; tap shows the dialog; confirm opens the site |
| `action-deeplink.apns` | Confirm logs the deep link `egoiexample://orders/42` |
| `image.apns` | Image attached by the extension |
| `other-provider.apns` | Shown normally, ignored by the SDK, no crash |
| `geopush.apns` | Silent; allow location, then `xcrun simctl location booted set 41.1579,-8.6291` to enter the area |

Turn on **Use my own dialog** to see the SwiftUI dialog instead of the SDK's alert.

The SDK logs to Console.app (subsystem `com.egoiapp.pushkit`, debug level in this example).

## Run on a device with E-goi

1. Copy `Config/Secrets.xcconfig.example` to `Config/Secrets.xcconfig` and fill in your team, bundle ID, App Group, E-goi App ID and **push SDK key**. That file is git-ignored.
2. Download `GoogleService-Info.plist` from your Firebase project into `EgoiPushExample/`. It is git-ignored too.
3. Run on a device, allow notifications, and send a campaign from E-goi.

Never use your E-goi account API key here: it would ship inside the app.
