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
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
    }

    /// Current authorization status.
    public var status: CLAuthorizationStatus { locationManager.authorizationStatus }

    /// Asks for "When In Use" permission. Returns at once if the user already decided.
    @discardableResult
    public func requestWhenInUseAuthorization() async -> CLAuthorizationStatus {
        guard status == .notDetermined else { return status }
        return await waitForDecision { $0.requestWhenInUseAuthorization() }
    }

    /// Asks for "Always" permission. iOS shows this prompt at most once.
    @discardableResult
    public func requestAlwaysAuthorization() async -> CLAuthorizationStatus {
        switch status {
        case .notDetermined, .authorizedWhenInUse:
            return await waitForDecision { $0.requestAlwaysAuthorization() }
        default:
            return status
        }
    }

    private var locationManager: CLLocationManager {
        if let manager { return manager }
        let manager = CLLocationManager()
        manager.delegate = self
        self.manager = manager
        return manager
    }

    /// Resolves when the delegate reports a new status or the system prompt is dismissed. If no
    /// prompt appears within a second (iOS decided not to show it), returns the current status.
    private func waitForDecision(_ request: (CLLocationManager) -> Void) async -> CLAuthorizationStatus {
        let manager = locationManager
        observeAppState()
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            promptVisible = false
            request(manager)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, !self.promptVisible else { return }
                self.resumeAll(with: self.status)
            }
        }
    }

    private func observeAppState() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.promptVisible = true }
            })
        observers.append(
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.promptVisible else { return }
                    self.promptVisible = false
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
        guard status != .notDetermined else { return }
        Task { @MainActor in self.resumeAll(with: status) }
    }
}
