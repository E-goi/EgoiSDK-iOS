import Foundation

/// A geopush waiting for the user to enter its area. Persisted in the App Group.
struct PendingGeoPush: Codable, Equatable, Sendable {
    let message: EgoiMessage
    let addedAt: Date
    let expiresAt: Date?

    func isExpired(at date: Date) -> Bool {
        expiresAt.map { $0 <= date } ?? false
    }
}

/// Shows geopush notifications when the user enters their area.
///
/// Pending geopushes are stored in the App Group, so they survive the app being terminated.
/// Expiry is an absolute date, checked on every event and on start, instead of a timer.
@MainActor
final class GeoPushEngine {
    /// iOS monitors at most 20 areas per app.
    static let maxAreas = 20

    typealias Deliver = @MainActor (EgoiMessage) async -> Void

    private let monitor: GeoMonitoring
    private let store: SharedStore
    private let deliver: Deliver
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    private let log = EgoiLog("geopush")
    private var eventTask: Task<Void, Never>?

    init(
        monitor: GeoMonitoring = CLMonitorAdapter.shared,
        store: SharedStore,
        calendar: Calendar = .current,
        now: @escaping @Sendable () -> Date = { Date() },
        deliver: @escaping Deliver
    ) {
        self.monitor = monitor
        self.store = store
        self.calendar = calendar
        self.now = now
        self.deliver = deliver
    }

    var pending: [String: PendingGeoPush] {
        store.value([String: PendingGeoPush].self, for: .geoPushes) ?? [:]
    }

    /// Removes expired geopushes, re-syncs the monitor with the stored list and starts listening.
    func start() async {
        var pending = pending
        let expired = pending.filter { $0.value.isExpired(at: now()) }.map(\.key)
        expired.forEach { pending[$0] = nil }
        save(pending)

        let monitored = Set(await monitor.identifiers())
        for identifier in monitored where pending[identifier] == nil {
            await monitor.remove(identifier: identifier)
        }
        for (identifier, item) in pending where !monitored.contains(identifier) {
            await addArea(identifier, item.message)
        }

        guard eventTask == nil else { return }
        let events = await monitor.events()
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                await self.handle(event)
            }
        }
        log.debug("Geopush started with \(pending.count) pending areas")
    }

    func stop() {
        eventTask?.cancel()
        eventTask = nil
    }

    /// Starts monitoring the area of a geopush. Returns `false` when the message isn't a geopush.
    @discardableResult
    func schedule(_ message: EgoiMessage) async -> Bool {
        guard let geo = message.geo else { return false }
        let current = now()
        var pending = pending.filter { !$0.value.isExpired(at: current) }

        if pending[message.hash] == nil, pending.count >= Self.maxAreas, let evicted = Self.evictionCandidate(in: pending) {
            log.info("Area limit reached; dropping geopush \(evicted)")
            pending[evicted] = nil
            await monitor.remove(identifier: evicted)
        }

        pending[message.hash] = PendingGeoPush(
            message: message,
            addedAt: current,
            expiresAt: geo.lifetime.map { current.addingTimeInterval($0) }
        )
        save(pending)
        await addArea(message.hash, message)
        log.info("Monitoring area for geopush \(message.hash)")
        return true
    }

    func handle(_ event: GeoEvent) async {
        guard event.state == .satisfied else { return }
        var pending = pending

        guard let item = pending[event.identifier] else {
            await monitor.remove(identifier: event.identifier)
            return
        }
        if item.isExpired(at: now()) {
            pending[event.identifier] = nil
            save(pending)
            await monitor.remove(identifier: event.identifier)
            log.info("Geopush \(event.identifier) expired")
            return
        }
        if let window = item.message.geo?.timeWindow, !window.contains(now(), calendar: calendar) {
            // Keep monitoring: the user may come back inside the window.
            log.info("Geopush \(event.identifier) entered outside its time window")
            return
        }

        pending[event.identifier] = nil
        save(pending)
        await monitor.remove(identifier: event.identifier)
        await deliver(item.message)
    }

    /// The soonest to expire; without expiry, the oldest.
    static func evictionCandidate(in pending: [String: PendingGeoPush]) -> String? {
        pending.min { lhs, rhs in
            switch (lhs.value.expiresAt, rhs.value.expiresAt) {
            case let (l?, r?): return l < r
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return lhs.value.addedAt < rhs.value.addedAt
            }
        }?.key
    }

    private func addArea(_ identifier: String, _ message: EgoiMessage) async {
        guard let geo = message.geo else { return }
        await monitor.add(identifier: identifier, latitude: geo.latitude, longitude: geo.longitude, radius: geo.radius)
    }

    private func save(_ pending: [String: PendingGeoPush]) {
        store.set(pending, for: .geoPushes)
    }
}
