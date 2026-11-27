# Geopush

Show a campaign when the user enters an area.

## Overview

A geopush arrives as a background push with an area (center and radius), an optional lifetime and an optional time of day. Instead of showing it straight away, the SDK monitors the area with `CLMonitor`. When the user enters the area within the time window, the SDK shows the notification and reports it as received.

Pending geopushes are stored in the App Group. Monitoring continues after the app is closed: iOS relaunches the app in the background when the user enters an area, and ``EgoiPush/configure(_:)`` picks up where it left off.

## Requirements

- Add `NSLocationWhenInUseUsageDescription` and `NSLocationAlwaysAndWhenInUseUsageDescription` to Info.plist.
- Ask for permission with ``LocationPermissions``:

```swift
await EgoiPush.shared.location.requestWhenInUseAuthorization()
// Later, to receive geopushes with the app in the background or closed:
await EgoiPush.shared.location.requestAlwaysAuthorization()
```

The SDK doesn't use continuous location updates, so you don't need the *Location updates* background mode.

## Limits

- iOS monitors at most 20 areas per app. When a new geopush arrives and the limit is reached, the one that expires soonest is dropped.
- If the user enters the area outside the time window, the area stays monitored. It triggers again only after the user leaves and comes back.

## Turning it off

Pass `geoPushEnabled: false` to the configuration. The SDK then never uses Core Location, and geopush payloads are ignored.
