#if DEBUG
import AppKit
import SwiftUI

/// `CacheBroom --snapshot <folder>` renders the panel to PNG files for the README. Set
/// CACHEBROOM_DEMO_SIZES to use a home folder made by scripts/demo_home.py. It never deletes
/// anything.
@MainActor
enum Snapshot {
    static func run(directory: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            let store = demoStore() ?? CacheStore()
            await store.scan()
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                store.selection = Set(store.visibleGroups.prefix(2).flatMap(\.items).map(\.id))
                await render(store, "\(directory)/panel-\(suffix).png", appearance)
                store.selectSafe()
                let careful = store.groups.flatMap(\.items).filter { $0.safety == .care && store.size(of: $0) > 0 }
                store.selection.formUnion(careful.map(\.id))
                store.askToClear()
                await render(store, "\(directory)/confirm-\(suffix).png", appearance)
                store.cancelClear()
            }
            exit(0)
        }
        app.run()
    }

    private static func demoStore() -> CacheStore? {
        guard let path = ProcessInfo.processInfo.environment["CACHEBROOM_DEMO_SIZES"],
              let data = FileManager.default.contents(atPath: path),
              let sizes = try? JSONDecoder().decode([String: Int64].self, from: data) else { return nil }
        return CacheStore(home: (path as NSString).deletingLastPathComponent, demoSizes: sizes)
    }

    private static func render(_ store: CacheStore, _ path: String, _ appearance: NSAppearance.Name) async {
        let expanded = Set(store.visibleGroups.prefix(2).map(\.id))
        let view = NSHostingView(rootView: PanelView(store: store, expanded: expanded)
            .background(Color(nsColor: .windowBackgroundColor))
            // Draws controls in their active colours without taking focus from the user's apps.
            .environment(\.controlActiveState, .key)
            .environment(\.appearsActive, true))
        view.frame = CGRect(x: 0, y: 0, width: 380, height: 540)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        try? await Task.sleep(for: .seconds(1))
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
