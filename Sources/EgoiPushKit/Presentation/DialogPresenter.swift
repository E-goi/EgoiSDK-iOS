import UIKit

/// Shows the default in-app alert for a notification with a call to action.
@MainActor
final class DialogPresenter {
    /// Waits until the app is active (the tap may have launched it), then shows a system alert on
    /// the top-most view controller of the foreground window.
    func present(
        _ message: EgoiMessage,
        action: EgoiAction,
        onConfirm: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) async {
        await AppState.waitUntilActive()

        guard let presenter = Self.topViewController() else {
            EgoiLog("dialog").error("No window to present the E-goi dialog on")
            return
        }

        let alert = UIAlertController(title: message.title, message: message.body, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: action.cancelTitle, style: .cancel) { _ in onCancel() })
        alert.addAction(UIAlertAction(title: action.title, style: .default) { _ in onConfirm() })
        presenter.present(alert, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.keyWindow ?? scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first

        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// Opens the link of a confirmed action.
@MainActor
final class ActionRouter {
    private let deepLinkHandler: @MainActor (URL, EgoiMessage) -> Bool
    private let openURL: @MainActor (URL) -> Void

    /// - Parameter deepLinkHandler: Returns `true` when the app handled the deep link.
    init(
        deepLinkHandler: @escaping @MainActor (URL, EgoiMessage) -> Bool,
        openURL: @escaping @MainActor (URL) -> Void = { UIApplication.shared.open($0) }
    ) {
        self.deepLinkHandler = deepLinkHandler
        self.openURL = openURL
    }

    func perform(_ action: EgoiAction, for message: EgoiMessage) {
        switch action.kind {
        case .deepLink:
            if !deepLinkHandler(action.url, message) {
                openURL(action.url)
            }
        case .url:
            // Web actions only open web pages, never other apps' URL schemes.
            guard let scheme = action.url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
                EgoiLog("actions").error("Ignoring action URL with scheme \(action.url.scheme ?? "none")")
                return
            }
            openURL(action.url)
        }
    }
}

@MainActor
enum AppState {
    /// Returns when `UIApplication` is active.
    static func waitUntilActive() async {
        guard UIApplication.shared.applicationState != .active else { return }
        let box = OneShotObserver()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.continuation = continuation
            box.token = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated { box.finish() }
            }
        }
    }
}

@MainActor
private final class OneShotObserver {
    var token: NSObjectProtocol?
    var continuation: CheckedContinuation<Void, Never>?

    func finish() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        continuation?.resume()
        continuation = nil
    }
}

/// Keeps the app alive for a short while so a request can finish after the app goes to the background.
@MainActor
final class BackgroundTask {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
