# Testing EgoiPushKit on a real device against staging

The simulator can't receive real APNs pushes, run the Notification Service Extension against a Firebase
payload, or test geofencing properly. This guide covers what has to be checked on a device. Use a **test
account** on staging, never a customer's.

## 1. Prerequisites

| What | Notes |
|---|---|
| iPhone, iOS 17+ | Notifications and location can't be tested on the simulator |
| Apple developer team | For signing, the Push Notifications capability and an App Group |
| Firebase project | With an **iOS app** whose bundle ID matches yours, and an **APNs key** uploaded (Project settings → Cloud Messaging) |
| E-goi staging test account | With a **push app** configured with that Firebase project's credentials, a list, and at least one contact |
| EgoiPushKit backend on staging | api-v3, reactivity-api and services with BB-30101 and BB-30102 deployed (done on staging 97) |
| A **push SDK key** of the push app | Create it with `POST /api/apps2/push/{appId}/sdk-keys` (shown once). Never use the account API key |

## 2. Configure the example app

1. Copy `Config/Secrets.xcconfig.example` to `Config/Secrets.xcconfig` (git-ignored) and fill in:

   ```
   EXAMPLE_BUNDLE_ID = com.yourcompany.pushexample
   EXAMPLE_DEVELOPMENT_TEAM = ABCDE12345
   EGOI_APP_GROUP = group.com.yourcompany.pushexample
   EGOI_APP_ID = <push app ID>
   EGOI_SDK_KEY = <push SDK key>
   EGOI_SERVER_URL = https:/$()/api-97.egoiapp.com
   ```

   `https:/$()/` is how xcconfig files write `https://` (a bare `//` starts a comment).
2. Download `GoogleService-Info.plist` for your bundle ID into `EgoiPushExample/` (git-ignored). Without
   it, the app runs with Firebase off and no token is ever registered.
3. In Xcode, select your team for **both** targets (`EgoiPushExample`, `NotificationService`). Automatic
   signing creates the App Group and the Push Notifications capability.
4. Run on the device. Open Console.app, select the device, and filter by subsystem `com.egoiapp.pushkit`.

## 3. Test plan

Mark each one with the result, the iOS version and the SDK version.

### Registration
- [ ] **Token registers**: tap *Allow notifications*. The log shows the token registered; in E-goi the
      device appears in the push app's contacts. Console: `Token registered in E-goi`.
- [ ] **Identity**: enter `email` + a contact's email, tap *Link this device*. The device is linked to that
      contact in E-goi.
- [ ] **Registered once**: relaunch the app. No second registration request unless the token changed.
- [ ] **Offline**: turn on airplane mode, launch, then turn it off. Registration happens when the
      connection returns (retries, then on the next app activation).
- [ ] **Wrong key**: set a bad `EGOI_SDK_KEY`. The app doesn't crash; Console shows the 401 and the
      delegate gets `didFailWith`.

### Notifications (send from E-goi: campaign to the test contact)
- [ ] **Plain push**: arrives with title and body. Tap → the log shows *Opened*; E-goi reports an *open*.
- [ ] **Received event**: E-goi reports *received* for each delivery. This comes from the extension: also
      test with the app **killed** and the screen **locked**.
- [ ] **Image**: the image appears in the notification (collapsed and expanded).
- [ ] **Action buttons** (campaign with a link): long-press shows the two buttons.
  - [ ] Tap the notification → the dialog appears; *confirm* opens the link and reports *open*;
        *cancel* reports *canceled*.
  - [ ] Confirm button on the lock screen → app opens, link opens.
  - [ ] Dismiss (swipe away) → *canceled* is reported.
- [ ] **Deep link** (action type deeplink, `egoiexample://orders/42`): confirm → the app shows the deep link in
      the log row. The example's delegate receives every deep link and only logs it, so a `tel:` link is logged
      but never opened. The SDK's own filter (only `http(s)` and the app's registered schemes) applies when no
      delegate handles the link; the unit tests cover it.
- [ ] **Foreground**: with the app open, a push shows as a banner.
- [ ] **Own dialog**: turn on *Use my own dialog* and repeat the action test: the SwiftUI alert appears
      and the events are still reported.
- [ ] **Other pushes**: send a notification that isn't from E-goi (a Firebase console test message). It
      shows normally and tapping it doesn't crash.
- [ ] **Badge**: with `resetOnOpen`, the badge clears when you open an E-goi notification.

### Geopush
- [ ] Allow location *While Using*, then *Always*.
- [ ] Send a geopush for an area around a place you can reach (or a spot you can set in Xcode's location
      simulation on a device). Entering the area shows the notification and reports *received*.
- [ ] **App killed**: send the geopush, force-quit the app, enter the area. The notification still appears
      (iOS relaunches the app in the background).
- [ ] **Outside the time window**: the notification doesn't show; it shows when you re-enter inside it.
- [ ] **Expiry**: after the campaign's duration, entering the area shows nothing.
- [ ] Geofencing off (`geoPushEnabled: false`): no location prompt, geopush payloads are ignored.

### Security
- [ ] A proxy (Proxyman / Charles) shows only `X-Egoi-Push-Key` on requests to `api-97.egoiapp.com`,
      never an account `Apikey`.
- [ ] No full SDK key (`egpk_…`, 48 characters) appears in the Console output at any log level.

## 4. Checking the result in E-goi

The device and its events show up in the push app's reports on the staging account. From the server side,
events can also be checked with the staging script (`bb30102-staging97.sh`) before the device run.

## 5. Reporting

Add the table of results to BB-30104. Open a separate ticket per failure, with the iOS version, device model,
the Console excerpt (without keys) and the payload that was sent.
