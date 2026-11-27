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

   Check the key before running: a push SDK key is exactly **48 characters** (`egpk_` + 43). This prints its
   length without showing it (expect `48`):

   ```sh
   grep '^EGOI_SDK_KEY' Config/Secrets.xcconfig | sed 's/^[^=]*=[[:space:]]*//' | tr -d '\n' | wc -c
   ```

   The SDK also refuses to start with a malformed key and says so in the app's log ("Configuration failed").
2. Download `GoogleService-Info.plist` for your bundle ID into `EgoiPushExample/` (git-ignored). Without
   it, the app runs with Firebase off and no token is ever registered.
3. In Xcode, select your team for **both** targets (`EgoiPushExample`, `NotificationService`). Automatic
   signing creates the App Group and the Push Notifications capability.
4. Run on the device. Open Console.app, select the device, and filter by subsystem `com.egoiapp.pushkit`.

## 3. Test plan

Mark each one with the result, the iOS version and the SDK version.

### Registration
- [x] **Token registers**: tap *Allow notifications*. The log shows the token registered; in E-goi the
      device appears in the push app's contacts. Console: `Token registered in E-goi`.
- [x] **Identity**: enter `email` + a contact's email, tap *Link this device*. The device is linked to that
      contact in E-goi.
- [x] **Registered once**: relaunch the app. No second registration request unless the token changed.
- [x] **Offline**: turn on airplane mode, launch, then turn it off. Registration happens when the
      connection returns (retries, then on the next app activation). (Simulator: run with
      `EGOI_SERVER_URL_OVERRIDE=https://egoi-offline.invalid` in the scheme's environment. The registration
      failed and was retried after 5, 10, 20 and 40 s; relaunching without the override registered it. Not yet
      seen: recovery within the same process, when the connection comes back mid-retry.)
- [x] **Wrong key**: set a bad `EGOI_SDK_KEY`. The app doesn't crash; Console shows the 401 and the
      delegate gets `didFailWith`. (Simulator, revoked key: "Token registration failed: E-goi returned HTTP 401",
      the example logs "Error: E-goi returned HTTP 401.", no crash. `identify` throws the same error to its caller.
      A malformed key never gets this far: `configure` refuses it.)

### Notifications (send from E-goi: campaign to the test contact)
- [x] **Plain push**: arrives with title and body. Tap → the log shows *Opened*; E-goi reports an *open*.
      (Simulator: banner shows title and body; tapping it logs *Opened* and "Sent event open". Still to see in
      the E-goi report on the device.)
- [x] **Received event**: E-goi reports *received* for each delivery. This comes from the extension: also
      test with the app **killed** and the screen **locked**. (The simulator never launches the extension; on a device this was
      confirmed. Also covered by unit tests of the real `NotificationContentProcessor` only: event queued and sent with
      the push key, kept in the outbox when sending fails. Device needed for the real launch.)
- [x] **Image**: the image appears in the notification (collapsed and expanded). (Download and attachment are
      unit-tested, including a failed download; seeing it needs the extension, so a device.)
- [x] **Action buttons** (campaign with a link): long-press shows the two buttons. (Simulator: the example's
      *Register action buttons* button registers the category the extension would, since the extension doesn't
      run there; the payload carries `aps.category`.)
  - [x] Tap the notification → the dialog appears; *confirm* opens the link and reports *open*;
        *cancel* reports *canceled*. (Simulator, staging 97: events sent, SDK log "Sent event …".)
  - [x] Confirm button on the lock screen → app opens, link opens. (Simulator: on the expanded banner, reports
        *open* and opens the link; *Not now* reports *canceled*. Same response path as the lock screen.)
  - [x] Dismiss (swipe away) → *canceled* is reported. (Simulator: clearing one notification from the list.
        *Clear All* on a stack of notifications reported nothing.)
- [x] **Deep link** (action type deeplink, `egoiexample://orders/42`): confirm → the app shows the deep link in
      the log row. The example's delegate receives every deep link and only logs it, so a `tel:` link is logged
      but never opened. The SDK's own filter (only `http(s)` and the app's registered schemes) applies when no
      delegate handles the link; the unit tests cover it.
- [x] **Foreground**: with the app open, a push shows as a banner. (Simulator)
- [x] **Own dialog**: turn on *Use my own dialog* and repeat the action test: the SwiftUI alert appears
      and the events are still reported.
- [x] **Other pushes**: send a notification that isn't from E-goi (a Firebase console test message) with the app in
      the **background**. It shows normally and tapping it doesn't crash. (In the foreground iOS shows nothing
      unless the app's own delegate presents it, with or without the SDK.)
- [x] **Badge**: with `resetOnOpen`, the badge clears when you open an E-goi notification. (Simulator: a push
      with `badge: 3` shows 3 on the icon; opening it clears it.)

### Geopush
- [x] Allow location *While Using*, then *Always*. (Simulator: both prompts appear; the status returned by the
      request is correct each time, and a repeated *Always* request returns at once.)
> The iOS Simulator can't monitor areas (CoreLocation reports "condition unsupported") and `simctl push`
> can't deliver silent pushes, so none of the geopush items could be tested there. The example's *Simulate a
> geopush* button hands the SDK the payload without a push, for use on a device.

- [x] Send a geopush for an area around a place you can reach (or a spot you can set in Xcode's location
      simulation on a device). Entering the area shows the notification and reports *received*.
- [x] **App killed**: send the geopush, force-quit the app, enter the area. The notification still appears
      (iOS relaunches the app in the background).
- [x] **Outside the time window**: the notification doesn't show; it shows when you re-enter inside it.
- [x] **Expiry**: after the campaign's duration, entering the area shows nothing.
- [x] Geofencing off (`geoPushEnabled: false`): no location prompt, geopush payloads are ignored. (Simulator,
      run with `EGOI_GEOPUSH=off`: no prompt, nothing monitored.)

### Security
- [x] A proxy (Proxyman / Charles) shows only `X-Egoi-Push-Key` on requests to `api-97.egoiapp.com`,
      never an account `Apikey`. (Checked with a local capture server instead of a proxy: token, identity and
      event requests carried only `X-Egoi-Push-Key`, 48 characters, and no `Apikey` header.)
- [x] No full SDK key (`egpk_…`, 48 characters) appears in the Console output at any log level. (Simulator:
      no `egpk_` anywhere in 3 hours of debug-level system log, about 1.5 million lines.)

### Simulator helpers

For runs on the simulator, set these in the scheme's environment (or via the device-interaction tool):

- `EGOI_SERVER_URL_OVERRIDE`: another server URL (an unreachable host tests offline behaviour; a local
  `http://127.0.0.1:PORT` server lets you inspect the requests).
- `EGOI_GEOPUSH=off`: starts the SDK with `geoPushEnabled: false`.

The example's *Debug* section has *Simulate a geopush* and *Register action buttons (simulator)*. Tap a
notification's banner within a few seconds of the push: tapping a cell in the notification list only reveals
its swipe buttons on the simulator.

## 4. Checking the result in E-goi

The device and its events show up in the push app's reports on the staging account. From the server side,
events can also be checked with the staging script (`bb30102-staging97.sh`) before the device run.

## 5. Reporting

Add the table of results to BB-30104. Open a separate ticket per failure, with the iOS version, device model,
the Console excerpt (without keys) and the payload that was sent.
