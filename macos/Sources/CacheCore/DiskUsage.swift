import Foundation

public enum DiskUsage {
    /// Allocated bytes below `paths`, like `du`: symlinks are not followed, other volumes are
    /// skipped, and a hard-linked file is counted once.
    public static func bytes(of paths: [String]) -> Int64 {
        struct FileID: Hashable { let device: dev_t; let inode: ino_t }
        var seen = Set<FileID>()
        var total: Int64 = 0

        walk(paths) { entry in
            guard let info = entry.fts_statp?.pointee else { return }
            switch Int32(entry.fts_info) {
            case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
                if info.st_nlink > 1,
                   !seen.insert(FileID(device: info.st_dev, inode: info.st_ino)).inserted { return }
                total += Int64(info.st_blocks) * 512
            case FTS_D where entry.fts_level > 0:
                total += Int64(info.st_blocks) * 512
            default:
                break
            }
        }
        return total
    }

    /// Physical depth-first walk. Directories are visited before (FTS_D) and after (FTS_DP) their
    /// contents.
    static func walk(_ paths: [String], visit: (FTSENT) -> Void) {
        guard !paths.isEmpty else { return }
        var arguments: [UnsafeMutablePointer<CChar>?] = paths.map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(stream) }
        while let entry = fts_read(stream) { visit(entry.pointee) }
    }
}
