import Foundation
import Testing
@testable import CacheBroom
@testable import CacheCore

@MainActor @Suite struct CacheStoreTests {
    @Test func scansSelectsAndClears() async throws {
        let home = try FakeHome()
        try home.file(".npm/_cacache/a", bytes: 2_000_000)
        try home.file(".cache/huggingface/hub/model", bytes: 1_000_000)
        try home.file(".cache/huggingface/token")
        let store = CacheStore(home: home.path)

        await store.scan()
        #expect(store.visibleGroups.map(\.name) == ["npm", "Hugging Face"])

        store.selectSafe()
        #expect(store.selectedItems.map(\.name) == ["Package downloads"])

        // Nothing is deleted without going through the confirmation step.
        await store.confirmClear()
        #expect(home.exists(".npm/_cacache/a"))

        store.askToClear()
        await store.confirmClear()
        #expect(!home.exists(".npm/_cacache/a"))
        #expect(home.exists(".cache/huggingface/hub/model") && home.exists(".cache/huggingface/token"))
        #expect(store.visibleGroups.map(\.name) == ["Hugging Face"])
        #expect(store.selection.isEmpty && store.phase == .browsing)
        let outcome = try #require(store.outcome)
        #expect(outcome.freed >= 2_000_000 && outcome.failures.isEmpty)
    }

    @Test func clearingDuringAScanFinishesWithFreshSizes() async throws {
        let home = try FakeHome()
        try home.file(".npm/_cacache/a", bytes: 1_000_000)
        try home.file(".cache/uv/b", bytes: 1_000_000)
        let store = CacheStore(home: home.path)
        await store.scan()
        store.selectSafe()
        store.askToClear()

        async let rescan: Void = store.scan()
        await store.confirmClear()
        await rescan
        #expect(store.total == 0)
        #expect(!store.isScanning)
    }
}
