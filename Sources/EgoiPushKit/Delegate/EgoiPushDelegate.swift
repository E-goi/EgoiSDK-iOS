import Foundation

/// Receives E-goi notification events. Every method is optional.
@MainActor
public protocol EgoiPushDelegate: AnyObject {
    /// The user tapped a notification that has a call to action.
    ///
    /// Return `true` (default) to let the SDK show its alert. Return `false` to show your own UI;
    /// then call ``EgoiPush/performAction(for:)`` or ``EgoiPush/dismissAction(for:)`` when the user decides.
    func egoiPush(_ push: EgoiPush, shouldPresentDialogFor message: EgoiMessage) -> Bool

    /// The user confirmed an action of type deeplink. Route `url` inside your app.
    ///
    /// If no delegate is set, the SDK asks the system to open the URL.
    func egoiPush(_ push: EgoiPush, didReceiveDeepLink url: URL, message: EgoiMessage)

    /// The user opened a notification that has no call to action.
    func egoiPush(_ push: EgoiPush, didOpen message: EgoiMessage)

    /// Something failed in the background (registration, event sending…). For logging or analytics.
    func egoiPush(_ push: EgoiPush, didFailWith error: EgoiPushError)
}

extension EgoiPushDelegate {
    public func egoiPush(_ push: EgoiPush, shouldPresentDialogFor message: EgoiMessage) -> Bool { true }
    public func egoiPush(_ push: EgoiPush, didReceiveDeepLink url: URL, message: EgoiMessage) {}
    public func egoiPush(_ push: EgoiPush, didOpen message: EgoiMessage) {}
    public func egoiPush(_ push: EgoiPush, didFailWith error: EgoiPushError) {}
}
