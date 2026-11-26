import CoreLocation
import Foundation

enum GeoState: Sendable, Equatable {
    case satisfied
    case unsatisfied
    case unknown
}

struct GeoEvent: Sendable, Equatable {
    let identifier: String
    let state: GeoState
}

/// Area monitoring. `CLMonitor` in production, a fake in tests.
protocol GeoMonitoring: Sendable {
    /// Events for every monitored area. Call once.
    func events() async -> AsyncStream<GeoEvent>
    func add(identifier: String, latitude: Double, longitude: Double, radius: Double) async
    func remove(identifier: String) async
    func identifiers() async -> [String]
}

/// `CLMonitor` (iOS 17) wrapper.
///
/// The system keeps monitoring after the app is terminated and relaunches it in the background
/// when an area is entered. The app must then recreate the monitor with the same name, which
/// `EgoiPush.configure(_:)` does. Only one monitor with a given name may exist per process, so
/// there is a single shared instance.
actor CLMonitorAdapter: GeoMonitoring {
    static let shared = CLMonitorAdapter()
    // CLMonitor only accepts letters and digits in names ("com.x.y" throws "Monitor name is not valid").
    private static let name = "EgoiPushKitGeopush"

    private var monitor: CLMonitor?
    private var stream: AsyncStream<GeoEvent>?

    func events() async -> AsyncStream<GeoEvent> {
        if let stream { return stream }
        let monitor = await ensureMonitor()
        let stream = AsyncStream<GeoEvent> { continuation in
            let task = Task {
                do {
                    for try await event in await monitor.events {
                        if #available(iOS 18, *), event.state == .unmonitored { Self.logUnmonitored(event) }
                        continuation.yield(GeoEvent(identifier: event.identifier, state: Self.state(event.state)))
                    }
                } catch {
                    EgoiLog("geopush").error("Area monitoring stopped: \(error.localizedDescription)")
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        self.stream = stream
        return stream
    }

    func add(identifier: String, latitude: Double, longitude: Double, radius: Double) async {
        let monitor = await ensureMonitor()
        let condition = CLMonitor.CircularGeographicCondition(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            radius: radius
        )
        // Assume "outside": if the device is already inside, CLMonitor reports `.satisfied` right away.
        await monitor.add(condition, identifier: identifier, assuming: .unsatisfied)
    }

    func remove(identifier: String) async {
        await ensureMonitor().remove(identifier)
    }

    func identifiers() async -> [String] {
        await ensureMonitor().identifiers
    }

    private func ensureMonitor() async -> CLMonitor {
        if let monitor { return monitor }
        let monitor = await CLMonitor(Self.name)
        self.monitor = monitor
        return monitor
    }

    /// `.unmonitored` means the system isn't watching the area; the event says why.
    @available(iOS 18, *)
    private static func logUnmonitored(_ event: CLMonitor.Event) {
        var reasons: [String] = []
        if event.authorizationDenied { reasons.append("location permission denied") }
        if event.authorizationDeniedGlobally { reasons.append("Location Services off") }
        if event.authorizationRestricted { reasons.append("location restricted") }
        if event.insufficientlyInUse { reasons.append("app not sufficiently in use") }
        if event.accuracyLimited { reasons.append("approximate location only") }
        if event.conditionUnsupported {
            reasons.append("condition unsupported (the iOS Simulator can't monitor areas; use a device)")
        }
        if event.conditionLimitExceeded { reasons.append("too many monitored areas") }
        if event.persistenceUnavailable { reasons.append("monitoring can't be stored") }
        if event.serviceSessionRequired { reasons.append("a CLServiceSession is required") }
        let why = reasons.isEmpty ? "no reason given" : reasons.joined(separator: ", ")
        EgoiLog("geopush").error("Area \(event.identifier) isn't being monitored: \(why)")
    }

    private static func state(_ state: CLMonitor.Event.State) -> GeoState {
        switch state {
        case .satisfied: return .satisfied
        case .unsatisfied: return .unsatisfied
        default: return .unknown
        }
    }
}
