import Foundation

/// Finds the caches that exist, using the shared catalog.json.
public struct Catalog: Sendable {
    private let home: String
    private var file: CatalogFile { .shared }

    public init(home: String = NSHomeDirectory()) {
        self.home = home
    }

    /// Groups whose folders exist right now.
    public func discover() -> [CacheGroup] {
        let known = file.groups.compactMap { group -> CacheGroup? in
            let items = group.items.compactMap { item -> CacheItem? in
                let paths = file.patterns(of: item).flatMap(expand)
                guard !paths.isEmpty else { return nil }
                return CacheItem(id: "\(group.name)/\(item.name)", name: item.name, paths: paths,
                                 safety: item.safety, note: item.note)
            }
            guard !items.isEmpty else { return nil }
            return CacheGroup(id: group.name, name: group.name, icon: group.icon,
                              apps: group.apps?.macos ?? [], items: items)
        }
        return known + discoverChromiumApps() + [discoverOthers()].compactMap { $0 }
    }

    // MARK: - Discovery beyond the catalog

    /// Electron apps that are not in the catalog, recognised by their "Code Cache" folder.
    private func discoverChromiumApps() -> [CacheGroup] {
        let root = file.chromium.roots.macos
        let claimed = claimedNames(under: root)
        return children(of: root).compactMap { name in
            guard !claimed.contains(name.lowercased()),
                  isRealDirectory("\(root)/\(name)/Code Cache") else { return nil }
            let paths = file.chromiumPatterns(name).flatMap(expand)
            let title = name.prefix(1).uppercased() + name.dropFirst()
            return CacheGroup(
                id: "app:\(name)", name: title, icon: "app", apps: [name],
                items: [CacheItem(id: "app:\(name)/cache", name: "App cache", paths: paths, safety: .safe)]
            )
        }
    }

    /// Everything else in the conventional cache folders, minus what macOS manages itself.
    private func discoverOthers() -> CacheGroup? {
        let ignored = file.discovery.ignore.macos ?? []
        let items = (file.discovery.roots.macos ?? []).flatMap { root -> [CacheItem] in
            let claimed = claimedNames(under: root)
            return children(of: root).compactMap { name in
                let path = "\(root)/\(name)"
                guard !name.hasPrefix("."), !claimed.contains(name.lowercased()),
                      !ignored.contains(where: { fnmatch($0, name, 0) == 0 }),
                      isRealDirectory(path) else { return nil }
                return CacheItem(id: "other:\(path)", name: name, paths: ["\(home)/\(path)"],
                                 safety: .care, note: "Not a tool CacheBroom recognises. Check it first.")
            }
        }
        guard !items.isEmpty else { return nil }
        return CacheGroup(id: "other", name: "Other caches", icon: "unknown", items: items)
    }

    /// First path component below `root` of every catalogued pattern. The whole folder is kept out
    /// of automatic discovery, so the parts the catalog leaves out on purpose stay hidden.
    private func claimedNames(under root: String) -> Set<String> {
        let prefix = root + "/"
        let patterns = file.groups.flatMap(\.items).flatMap(file.patterns)
        return Set(patterns.filter { $0.hasPrefix(prefix) }.map {
            String($0.dropFirst(prefix.count).prefix { $0 != "/" }).lowercased()
        })
    }

    // MARK: - File system helpers

    /// Resolves `*` components and drops anything missing or reached through a symlink.
    func expand(_ pattern: String) -> [String] {
        var matches = [""]
        for component in pattern.split(separator: "/").map(String.init) {
            matches = matches.flatMap { base -> [String] in
                let names = component.contains("*")
                    ? children(of: base).filter { fnmatch(component, $0, FNM_PERIOD) == 0 }
                    : [component]
                return names.map { base.isEmpty ? $0 : "\(base)/\($0)" }.filter(isRealDirectory)
            }
        }
        return matches.map { "\(home)/\($0)" }
    }

    private func children(of relative: String) -> [String] {
        let path = relative.isEmpty ? home : "\(home)/\(relative)"
        return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted()
    }

    private func isRealDirectory(_ relative: String) -> Bool {
        var info = stat()
        return lstat("\(home)/\(relative)", &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}
