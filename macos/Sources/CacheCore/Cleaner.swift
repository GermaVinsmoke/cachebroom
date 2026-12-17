import Foundation

/// Permanently deletes the contents of cache folders. The folders themselves stay in place.
public struct Cleaner: Sendable {
    public struct Failure: Sendable, Equatable {
        public let path: String
        public let reason: String
    }

    /// Folders that hold more than cache. Neither they nor any parent of them can be cleared.
    private static let protected = (CatalogFile.shared.protected.all + CatalogFile.shared.protected.macos)
        .map { $0.lowercased() }

    private let home: String

    public init(home: String = NSHomeDirectory()) {
        self.home = home
    }

    /// Why `path` must not be cleared, or nil when it may be.
    public func refusal(for path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.hasPrefix(home + "/"), !parts.contains(".."), !parts.contains("."),
              !parts.dropFirst().contains("") else {
            return "Outside your home folder"
        }
        let relative = String(path.dropFirst(home.count + 1))
        // Lowercased because the default macOS file system ignores case.
        let candidate = relative.lowercased()
        for item in Self.protected {
            if item == candidate || item.hasPrefix(candidate + "/") { return "Protected folder" }
        }
        guard let realHome = realpath(home), let real = realpath(path) else { return "Not found" }
        // Compared without case, since a catalog path may differ in case from the name on disk.
        guard real.lowercased() == "\(realHome)/\(relative)".lowercased() else { return "Reached through a symbolic link" }
        return nil
    }

    /// Deletes everything inside each folder, carrying on past files that cannot be removed.
    public func clear(_ paths: [String]) -> [Failure] {
        var failures: [Failure] = []
        for path in paths {
            if let reason = refusal(for: path) {
                // Already gone is the outcome that was asked for.
                if reason != "Not found" { failures.append(Failure(path: path, reason: reason)) }
                continue
            }
            removeContents(of: path, failures: &failures)
        }
        return failures
    }

    private func removeContents(of root: String, failures: inout [Failure]) {
        DiskUsage.walk([root]) { entry in
            let path = String(cString: entry.fts_path)
            switch Int32(entry.fts_info) {
            case FTS_D:
                // Go's module cache is read-only, so its folders need write access first.
                if let mode = entry.fts_statp?.pointee.st_mode, mode & S_IRWXU != S_IRWXU {
                    chmod(path, (mode & 0o7777) | S_IRWXU)
                }
            case FTS_DP:
                // A folder that still holds an undeletable file was already reported through it.
                if entry.fts_level > 0, rmdir(path) != 0, errno != ENOENT, errno != ENOTEMPTY {
                    failures.append(Failure(path: path, reason: String(cString: strerror(errno))))
                }
            case FTS_DNR, FTS_ERR, FTS_NS:
                if entry.fts_errno != ENOENT {
                    failures.append(Failure(path: path, reason: String(cString: strerror(entry.fts_errno))))
                }
            default:
                if unlink(path) != 0, errno != ENOENT {
                    failures.append(Failure(path: path, reason: String(cString: strerror(errno))))
                }
            }
        }
    }

    private func realpath(_ path: String) -> String? {
        guard let resolved = Darwin.realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
