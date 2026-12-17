import AppKit
import CacheCore
import Observation

@MainActor @Observable
final class CacheStore {
    enum Phase: Equatable {
        case browsing
        case confirming
        case clearing
    }

    struct Outcome: Equatable {
        let freed: Int64
        let failures: [Cleaner.Failure]
    }

    private(set) var groups: [CacheGroup] = []
    private(set) var sizes: [CacheItem.ID: Int64] = [:]
    private(set) var isScanning = false
    private(set) var lastScan: Date?
    private(set) var phase = Phase.browsing
    private(set) var outcome: Outcome?
    var selection: Set<CacheItem.ID> = []

    /// Bumped to make an in-flight scan drop its remaining results.
    private var scanGeneration = 0
    private static let backgroundInterval = Duration.seconds(6 * 60 * 60)
    private static let staleAfter: TimeInterval = 10 * 60
    private let home: String
    /// Pretend sizes by item id, for screenshots.
    private let demoSizes: [CacheItem.ID: Int64]?

    init(home: String = NSHomeDirectory(), demoSizes: [CacheItem.ID: Int64]? = nil) {
        self.home = home
        self.demoSizes = demoSizes
    }

    /// A store that scans now and keeps the menu bar figure current in the background.
    static func started() -> CacheStore {
        let store = CacheStore()
        Task {
            while !Task.isCancelled {
                await store.scan()
                try? await Task.sleep(for: backgroundInterval)
            }
        }
        return store
    }

    // MARK: - Derived values

    var total: Int64 { sizes.values.reduce(0, +) }

    /// Non-empty groups, largest first.
    var visibleGroups: [CacheGroup] {
        groups.filter { size(of: $0) > 0 }.sorted {
            (size(of: $0), $1.name) > (size(of: $1), $0.name)
        }
    }

    func size(of group: CacheGroup) -> Int64 {
        group.items.reduce(0) { $0 + size(of: $1) }
    }

    func size(of item: CacheItem) -> Int64 { sizes[item.id] ?? 0 }

    /// Non-empty items, largest first.
    func visibleItems(of group: CacheGroup) -> [CacheItem] {
        group.items.filter { size(of: $0) > 0 }.sorted { size(of: $0) > size(of: $1) }
    }

    var selectedItems: [CacheItem] {
        groups.flatMap(\.items).filter { selection.contains($0.id) && size(of: $0) > 0 }
    }

    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + size(of: $1) } }

    /// Names of open apps whose caches are selected.
    var runningSelectedApps: [String] {
        let hints = Set(groups.filter { group in
            group.items.contains { selection.contains($0.id) && size(of: $0) > 0 }
        }.flatMap(\.apps).map { $0.lowercased() })
        let names = NSWorkspace.shared.runningApplications.compactMap { app -> String? in
            let matches = [app.bundleIdentifier, app.localizedName].compactMap { $0?.lowercased() }
                .contains(where: hints.contains)
            return matches ? app.localizedName : nil
        }
        return Set(names).sorted()
    }

    // MARK: - Selection

    func selectSafe() {
        selection = Set(groups.flatMap(\.items).filter { $0.safety == .safe && size(of: $0) > 0 }.map(\.id))
    }

    // MARK: - Scanning

    func scanIfStale() async {
        if let lastScan, Date.now.timeIntervalSince(lastScan) < Self.staleAfter { return }
        await scan()
    }

    func scan() async {
        guard !isScanning, phase != .clearing else { return }
        isScanning = true
        scanGeneration += 1
        let generation = scanGeneration

        let catalog = Catalog(home: home)
        let found = await Task.detached(priority: .utility) { catalog.discover() }.value
        guard generation == scanGeneration else { return }
        groups = found
        let items = found.flatMap(\.items)
        let ids = Set(items.map(\.id))
        sizes = sizes.filter { ids.contains($0.key) }
        selection.formIntersection(ids)

        for await (id, bytes) in Self.measure(items) {
            guard generation == scanGeneration else { return }
            sizes[id] = demoSizes.map { $0[id] ?? 0 } ?? bytes
        }
        guard generation == scanGeneration else { return }
        lastScan = .now
        isScanning = false
    }

    /// Measures a few items at a time so a scan does not saturate the disk.
    private nonisolated static func measure(_ items: [CacheItem]) -> AsyncStream<(CacheItem.ID, Int64)> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                await withTaskGroup(of: (CacheItem.ID, Int64).self) { tasks in
                    var waiting = items.makeIterator()
                    func startNext() {
                        guard !Task.isCancelled, let item = waiting.next() else { return }
                        tasks.addTask { (item.id, DiskUsage.bytes(of: item.paths)) }
                    }
                    for _ in 0..<4 { startNext() }
                    while let result = await tasks.next() {
                        continuation.yield(result)
                        startNext()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Clearing

    func askToClear() {
        guard !selectedItems.isEmpty else { return }
        outcome = nil
        phase = .confirming
    }

    func cancelClear() {
        phase = .browsing
    }

    func dismissOutcome() {
        outcome = nil
    }

    func confirmClear() async {
        guard phase == .confirming else { return }
        let items = selectedItems
        let cleaner = Cleaner(home: home)
        let scanWasInterrupted = isScanning
        scanGeneration += 1
        isScanning = false
        phase = .clearing

        var freed: Int64 = 0
        var failures: [Cleaner.Failure] = []
        for item in items {
            let (before, after, failed) = await Task.detached(priority: .userInitiated) {
                let before = DiskUsage.bytes(of: item.paths)
                let failed = cleaner.clear(item.paths)
                return (before, DiskUsage.bytes(of: item.paths), failed)
            }.value
            freed += max(0, before - after)
            failures += failed
            sizes[item.id] = after
            selection.remove(item.id)
        }
        outcome = Outcome(freed: freed, failures: failures)
        phase = .browsing
        if scanWasInterrupted { await scan() }
    }
}
