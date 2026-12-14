import CoreLocation
import UIKit

/// Asks for location permission, needed for geopush.
///
/// "When In Use" is enough while the app is open. To receive geopushes with the app in the
/// background or closed, ask for "Always" after "When In Use" has been granted.
@MainActor
public final class LocationPermissions: NSObject {
    private var manager: CLLocationManager?
    private var waiters: [CheckedContinuation<CLAuthorizationStatus, Never>] = []
    private var promptVisible = false
    /// Identifies the latest request, so an old request's timeout can't end a newer one.
    private var requestCounter = 0
    /// The status when the request was made. CoreLocation also reports the unchanged status as soon as the
    /// delegate is set; that is not the user's answer.
    private var statusBeforeRequest: CLAuthorizationStatus?
    private var observers: [NSObjectProtocol] = []
    private let log = EgoiLog("location")

    override init() {
        super.init()
    }

    /// Current authorization status.
    public var status: CLAuthorizationStatus { locationManager.authorizationStatus }

    /// Asks for "When In Use" permission. Returns at once if the user already decided; otherwise waits for
    /// the answer and returns the resulting status.
    @discardableResult
    public func requestWhenInUseAuthorization() async -> CLAuthorizationStatus {
        guard status == .notDetermined else { return status }
        return await waitForDecision { $0.requestWhenInUseAuthorization() }
    }

    /// Asks for "Always" permission and returns the resulting status. iOS shows the upgrade prompt at most
    /// once; after that this returns the current status without waiting.
    @discardableResult
    public func requestAlwaysAuthorization() async -> CLAuthorizationStatus {
        switch status {
        case .notDetermined:
            return await waitForDecision { $0.requestAlwaysAuthorization() }
        case .authorizedWhenInUse:
            // Only the first upgrade request shows a prompt; later ones do nothing, so don't wait for them.
            guard !UserDefaults.standard.bool(forKey: Self.askedForAlwaysKey) else { return status }
            UserDefaults.standard.set(true, forKey: Self.askedForAlwaysKey)
            return await waitForDecision { $0.requestAlwaysAuthorization() }
        default:
            return status
        }
    }

    private static let askedForAlwaysKey = "com.egoiapp.pushkit.askedForAlwaysAuthorization"
    /// Safety net so a call can never wait forever, for example if the prompt is never answered.
    private static let decisionTimeout: Duration = .seconds(120)

    private var locationManager: CLLocationManager {
        if let manager { return manager }
        let manager = CLLocationManager()
        manager.delegate = self
        self.manager = manager
        return manager
    }

    /// Resolves when the authorization status changes, when the system prompt closes without a change
    /// (for example "Keep Only While Using"), or after a long timeout.
    ///
    /// It doesn't guess that "no prompt appeared" after a short delay: a prompt that is on screen for a few
    /// seconds while the user reads it would be mistaken for that, and the stale status returned.
    private func waitForDecision(_ request: (CLLocationManager) -> Void) async -> CLAuthorizationStatus {
        let manager = locationManager
        observeAppState()
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            promptVisible = false
            requestCounter += 1
            let requestID = requestCounter
            statusBeforeRequest = manager.authorizationStatus
            log.info("Requesting location permission; status now \(manager.authorizationStatus.rawValue)")
            request(manager)
            Task { [weak self] in
                try? await Task.sleep(for: Self.decisionTimeout)
                guard let self, self.requestCounter == requestID, !self.waiters.isEmpty else { return }
                self.log.info("Location permission wait timed out; resuming with status \(self.status.rawValue)")
                self.resumeAll(with: self.status)
            }
        }
    }

    private func observeAppState() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.log.info("App resigned active: prompt is visible")
                    self?.promptVisible = true
                }
            })
        observers.append(
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.promptVisible else { return }
                    self.promptVisible = false
                    self.log.info("App active again; resuming with status \(self.status.rawValue)")
                    self.resumeAll(with: self.status)
                }
            })
    }

    private func resumeAll(with status: CLAuthorizationStatus) {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: status) }
    }
}

extension LocationPermissions: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            // Only a change is an answer: the first callback repeats the current status.
            self.log.info("Authorization callback: \(status.rawValue) (before: \(self.statusBeforeRequest?.rawValue ?? -1))")
            guard let before = self.statusBeforeRequest, status != before else { return }
            self.resumeAll(with: status)
        }
    }
}
