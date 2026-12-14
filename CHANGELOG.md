# Changelog

All notable changes to this project are documented here. Versions follow [Semantic Versioning](https://semver.org).

Write new entries under `## [Unreleased]`. `scripts/release.sh bump X.Y.Z` turns them into the `## [X.Y.Z] - YYYY-MM-DD` heading of the release. `scripts/release.sh verify` and the Release workflow refuse to release a version whose heading is missing or marked as planned.

## [Unreleased]

### 1.0.0 (planned)

First release of the Push module, the Swift Package that replaces EgoiPushLibrary 2.x.

- The package is now `EgoiSDK` (repository `EgoiSDK-iOS`), a multi-module SDK. Push is the first module, in `Sources/Push`. The `EgoiPushKit` and `EgoiPushKitExtension` products and their APIs are unchanged.
- Swift Package Manager, iOS 17+, Swift 6 strict concurrency.
- Authentication with a push-scoped SDK key instead of the account API key. Requires the matching E-goi API release.
- `EgoiPushKitExtension` library for the Notification Service Extension: images, buttons, received event and badge.
- Automatic integration that forwards non-E-goi notifications to the app's own delegate, or manual integration.
- Persistent event queue with retries; persistent geopush on `CLMonitor`, with time windows that can cross midnight.
- No crashes on unexpected payloads; no automatic permission prompts.
