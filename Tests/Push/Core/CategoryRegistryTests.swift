import Foundation
import Testing

@testable import EgoiPushCore

@Suite("Notification categories")
struct CategoryRegistryTests {
    let system = FakeCategoryStore()
    let store = SharedStore(backing: InMemoryStore())
    let action = EgoiAction(kind: .url, title: "Open", cancelTitle: "Close", url: URL(string: "https://e-goi.com")!)

    @Test func registersCategoryForMessageWithAction() async {
        let registry = CategoryRegistry(system: system, store: store)

        let identifier = await registry.register(for: .sample(hash: "h1", action: action))

        #expect(identifier == "egoi.h1")
        #expect(
            await system.descriptors["egoi.h1"] == CategoryDescriptor(identifier: "egoi.h1", confirmTitle: "Open", cancelTitle: "Close"))
    }

    @Test func noActionNoCategory() async {
        let registry = CategoryRegistry(system: system, store: store)
        #expect(await registry.register(for: .sample()) == nil)
        #expect(await system.descriptors.isEmpty)
    }

    @Test func waitsUntilCategoryIsVisible() async {
        await system.setVisibilityDelay(3)
        let registry = CategoryRegistry(system: system, store: store)

        let identifier = await registry.register(for: .sample(hash: "h1", action: action))

        #expect(identifier == "egoi.h1")
        #expect(await system.identifierReads >= 3)
    }

    @Test func removesCategoryAndLegacyOnes() async {
        let registry = CategoryRegistry(system: system, store: store)
        _ = await registry.register(for: .sample(hash: "h1", action: action))

        await registry.remove(forMessageHash: "h1")

        #expect(await system.descriptors.isEmpty)
        #expect(await system.removed.contains(["egoi.h1", "h1", "temp_cat"]))
    }

    @Test func prunesStaleCategories() async {
        let clock = TestClock()
        let registry = CategoryRegistry(system: system, store: store, now: { clock.now })
        _ = await registry.register(for: .sample(hash: "old", action: action))
        clock.advance(8 * 24 * 3600)
        _ = await registry.register(for: .sample(hash: "new", action: action))

        await registry.prune()

        #expect(await Set(system.descriptors.keys) == ["egoi.new"])
    }
}

actor FakeCategoryStore: CategoryStoring {
    private(set) var descriptors: [String: CategoryDescriptor] = [:]
    private(set) var removed: [Set<String>] = []
    private(set) var identifierReads = 0
    private var hiddenReads = 0

    /// The next `count` reads don't include newly added categories, like the system's async update.
    func setVisibilityDelay(_ count: Int) { hiddenReads = count }

    func identifiers() async -> Set<String> {
        identifierReads += 1
        if hiddenReads > 0 {
            hiddenReads -= 1
            return []
        }
        return Set(descriptors.keys)
    }

    func upsert(_ descriptor: CategoryDescriptor) async {
        descriptors[descriptor.identifier] = descriptor
    }

    func remove(_ identifiers: Set<String>) async {
        removed.append(identifiers)
        identifiers.forEach { descriptors[$0] = nil }
    }
}
