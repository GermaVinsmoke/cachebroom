import Foundation

public enum Safety: String, Sendable, Decodable {
    /// Rebuilt or re-downloaded automatically by the tool that owns it.
    case safe
    /// Can be cleared, but there is a cost worth reading about first (see `CacheItem.note`).
    case care
}

/// One clearable entry, e.g. "npx packages". It may cover several folders.
public struct CacheItem: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let paths: [String]
    public let safety: Safety
    public let note: String?

    public init(id: String, name: String, paths: [String], safety: Safety, note: String? = nil) {
        self.id = id
        self.name = name
        self.paths = paths
        self.safety = safety
        self.note = note
    }
}

/// A tool or app that owns caches, e.g. "npm".
public struct CacheGroup: Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Icon name from catalog.json. Each app draws its own version.
    public let icon: String
    /// Bundle identifiers or app names that should be quit before clearing.
    public let apps: [String]
    public let items: [CacheItem]

    public init(id: String, name: String, icon: String, apps: [String] = [], items: [CacheItem]) {
        self.id = id
        self.name = name
        self.icon = icon
        self.apps = apps
        self.items = items
    }
}
