import Foundation
import Testing

@testable import EgoiPushCore
@testable import EgoiPushKit

@MainActor
@Suite("Geopush")
struct GeoPushEngineTests {
    let monitor = FakeGeoMonitor()
    let store = SharedStore(backing: InMemoryStore())
    let clock = MutableClock()
    let delivered = Delivered()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func makeEngine() -> GeoPushEngine {
        let delivered = delivered
        let clock = clock
        return GeoPushEngine(monitor: monitor, store: store, calendar: calendar, now: { clock.now }) { delivered.messages.append($0) }
    }

    @Test func schedulesOnlyGeopushes() async {
        let engine = makeEngine()

        #expect(await engine.schedule(geoMessage(hash: "g1")))
        #expect(!(await engine.schedule(EgoiMessage(hash: "plain"))))

        #expect(await monitor.areas.keys.sorted() == ["g1"])
        #expect(engine.pending.keys.sorted() == ["g1"])
    }

    @Test func entersAreaDeliversOnceAndStopsMonitoring() async {
        let engine = makeEngine()
        await engine.schedule(geoMessage(hash: "g1"))

        await engine.handle(GeoEvent(identifier: "g1", state: .satisfied))
        await engine.handle(GeoEvent(identifier: "g1", state: .satisfied))

        #expect(delivered.messages.map(\.hash) == ["g1"])
        #expect(await monitor.areas.isEmpty)
        #expect(engine.pending.isEmpty)
    }

    @Test func ignoresExitAndUnknownStates() async {
        let engine = makeEngine()
        await engine.schedule(geoMessage(hash: "g1"))

        await engine.handle(GeoEvent(identifier: "g1", state: .unsatisfied))
        await engine.handle(GeoEvent(identifier: "g1", state: .unknown))

        #expect(delivered.messages.isEmpty)
        #expect(engine.pending.count == 1)
    }

    @Test func expiredGeopushIsDroppedNotShown() async {
        let engine = makeEngine()
        await engine.schedule(geoMessage(hash: "g1", lifetime: 60))

        clock.advance(61)
        await engine.handle(GeoEvent(identifier: "g1", state: .satisfied))

        #expect(delivered.messages.isEmpty)
        #expect(engine.pending.isEmpty)
        #expect(await monitor.areas.isEmpty)
    }

    @Test func outsideTimeWindowKeepsMonitoring() async throws {
        let engine = makeEngine()
        let window = try #require(TimeWindow(start: "09:00", end: "18:00"))
        clock.set(calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 20))!)
        await engine.schedule(geoMessage(hash: "g1", window: window))

        await engine.handle(GeoEvent(identifier: "g1", state: .satisfied))
        #expect(delivered.messages.isEmpty)
        #expect(engine.pending.count == 1)

        clock.set(calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 10))!)
        await engine.handle(GeoEvent(identifier: "g1", state: .satisfied))
        #expect(delivered.messages.map(\.hash) == ["g1"])
    }

    @Test func unknownAreaIsRemoved() async {
        let engine = makeEngine()
        await monitor.seed("orphan")

        await engine.handle(GeoEvent(identifier: "orphan", state: .satisfied))

        #expect(await monitor.areas.isEmpty)
        #expect(delivered.messages.isEmpty)
    }

    @Test func evictsSoonestToExpireAtTheLimit() async {
        let engine = makeEngine()
        for index in 0..<GeoPushEngine.maxAreas {
            await engine.schedule(geoMessage(hash: "g\(index)", lifetime: index == 7 ? 10 : 10_000))
        }

        await engine.schedule(geoMessage(hash: "new"))

        #expect(engine.pending.count == GeoPushEngine.maxAreas)
        #expect(engine.pending["g7"] == nil)
        #expect(engine.pending["new"] != nil)
        #expect(await monitor.areas["g7"] == nil)
    }

    @Test func startRestoresStateAfterRelaunch() async {
        // First launch: two geopushes, one expires.
        let first = makeEngine()
        await first.schedule(geoMessage(hash: "keep", lifetime: 3600))
        await first.schedule(geoMessage(hash: "expire", lifetime: 60))
        // The system lost one area and has one we don't know.
        await monitor.remove(identifier: "keep")
        await monitor.seed("stranger")
        clock.advance(120)

        // Relaunch: a new engine reads the same store.
        let second = makeEngine()
        await second.start()

        #expect(second.pending.keys.sorted() == ["keep"])
        #expect(await monitor.areas.keys.sorted() == ["keep"])

        // Events from the system reach the new engine.
        await monitor.emit(GeoEvent(identifier: "keep", state: .satisfied))
        for _ in 0..<50 where delivered.messages.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(delivered.messages.map(\.hash) == ["keep"])
        second.stop()
    }
}

@MainActor
final class Delivered {
    var messages: [EgoiMessage] = []
}
