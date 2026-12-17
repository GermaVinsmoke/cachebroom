import Foundation
import Testing
@testable import CacheCore

/// A throwaway home folder, so no test can reach the real one.
final class FakeHome {
    let path: String

    init() throws {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        // realpath turns /var into /private/var, which resolvingSymlinksInPath does not.
        let real = realpath(base, nil).map { pointer in defer { free(pointer) }; return String(cString: pointer) }
        path = "\(real ?? base)/cachebroom-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    deinit {
        chmod("\(path)/go/pkg/mod/example", 0o755)
        try? FileManager.default.removeItem(atPath: path)
    }

    @discardableResult
    func file(_ relative: String, bytes: Int = 10_000) throws -> String {
        let full = "\(path)/\(relative)"
        try FileManager.default.createDirectory(
            atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: URL(fileURLWithPath: full))
        return full
    }

    func exists(_ relative: String) -> Bool {
        FileManager.default.fileExists(atPath: "\(path)/\(relative)")
    }
}

@Suite struct CatalogTests {
    let home: FakeHome
    init() throws { home = try FakeHome() }

    private var allPaths: [String] {
        Catalog(home: home.path).discover().flatMap(\.items).flatMap(\.paths)
    }

    @Test func groupsKnownTools() throws {
        try home.file(".npm/_cacache/a")
        try home.file(".npm/_npx/b")
        try home.file("Library/pnpm/store/v10/c")
        let groups = Catalog(home: home.path).discover()
        #expect(groups.map(\.name) == ["npm", "pnpm"])
        #expect(groups[0].items.map(\.name) == ["Package downloads", "npx packages"])
    }

    @Test func leavesOutDataStoredNextToCaches() throws {
        try home.file(".cache/huggingface/token")
        try home.file(".cache/huggingface/hub/model")
        try home.file("Library/Caches/pypoetry/virtualenvs/app/bin/python")
        try home.file(".claude/projects/chat.jsonl")
        try home.file(".ollama/models/blob")
        try home.file("Library/Caches/JetBrains/IdeaIC2025.2/LocalHistory/changes")
        #expect(allPaths == ["\(home.path)/.cache/huggingface/hub"])
    }

    @Test func listsUnknownCachesAsNeedingCareButSkipsApple() throws {
        try home.file("Library/Caches/SomeTool/x")
        try home.file("Library/Caches/com.apple.Safari/x")
        let groups = Catalog(home: home.path).discover()
        #expect(groups.map(\.id) == ["other"])
        #expect(groups[0].items.map(\.name) == ["SomeTool"])
        #expect(groups[0].items[0].safety == .care)
    }

    @Test func findsElectronAppsWithoutTouchingTheirData() throws {
        try home.file("Library/Application Support/notes/Code Cache/x")
        try home.file("Library/Application Support/notes/Cache/x")
        try home.file("Library/Application Support/notes/Local Storage/important")
        try home.file("Library/Application Support/Other/Cache/not-chromium")
        let groups = Catalog(home: home.path).discover()
        #expect(groups.map(\.name) == ["Notes"])
        #expect(groups[0].items[0].paths.map { ($0 as NSString).lastPathComponent } == ["Cache", "Code Cache"])
    }

    @Test func expandsWildcards() throws {
        try home.file("Library/Developer/Xcode/iOS DeviceSupport/18.0/x")
        try home.file("Library/Developer/Xcode/Archives/app")
        #expect(allPaths == ["\(home.path)/Library/Developer/Xcode/iOS DeviceSupport"])
    }

    @Test func skipsSymlinkedFolders() throws {
        try home.file("elsewhere/data")
        try FileManager.default.createDirectory(atPath: "\(home.path)/.npm", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: "\(home.path)/.npm/_cacache", withDestinationPath: "\(home.path)/elsewhere")
        #expect(allPaths.isEmpty)
    }

    /// Guards future catalog entries: everything listed has to be something the cleaner accepts.
    @Test func everyCatalogEntryIsClearable() throws {
        for pattern in CatalogFile.shared.groups.flatMap(\.items).flatMap(CatalogFile.shared.patterns) {
            try home.file(pattern.replacingOccurrences(of: "*", with: "any20") + "/x", bytes: 1)
        }
        let cleaner = Cleaner(home: home.path)
        let paths = allPaths
        #expect(paths.count > 60)
        for path in paths { #expect(cleaner.refusal(for: path) == nil, "\(path)") }
    }

    @Test func itemIDsAreUnique() {
        let ids = CatalogFile.shared.groups.flatMap { group in group.items.map { "\(group.name)/\($0.name)" } }
        #expect(Set(ids).count == ids.count)
    }
}

@Suite struct CleanerTests {
    let home: FakeHome
    init() throws { home = try FakeHome() }

    @Test func emptiesFolderAndKeepsNeighbours() throws {
        try home.file(".npm/_cacache/a/b/c")
        try home.file(".npm/_cacache/.hidden")
        try home.file(".npm/keep")
        let target = "\(home.path)/.npm/_cacache"
        #expect(DiskUsage.bytes(of: [target]) >= 20_000)
        #expect(Cleaner(home: home.path).clear([target]).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target).isEmpty)
        #expect(DiskUsage.bytes(of: [target]) == 0)
        #expect(home.exists(".npm/keep"))
    }

    @Test func removesReadOnlyTreesLikeGoModules() throws {
        let file = try home.file("go/pkg/mod/example/main.go")
        chmod(file, 0o444)
        chmod("\(home.path)/go/pkg/mod/example", 0o555)
        #expect(Cleaner(home: home.path).clear(["\(home.path)/go/pkg/mod"]).isEmpty)
        #expect(!home.exists("go/pkg/mod/example"))
    }

    @Test func deletesLinksButNotWhatTheyPointAt() throws {
        try home.file("Documents/thesis")
        try home.file(".cache/uv/x")
        try FileManager.default.createSymbolicLink(
            atPath: "\(home.path)/.cache/uv/link", withDestinationPath: "\(home.path)/Documents")
        #expect(Cleaner(home: home.path).clear(["\(home.path)/.cache/uv"]).isEmpty)
        #expect(!home.exists(".cache/uv/link"))
        #expect(home.exists("Documents/thesis"))
    }

    @Test func reportsLockedFilesAndClearsTheRest() throws {
        let locked = try home.file(".cache/uv/locked/file")
        try home.file(".cache/uv/other")
        chflags(locked, UInt32(UF_IMMUTABLE))
        defer { chflags(locked, 0) }
        let failures = Cleaner(home: home.path).clear(["\(home.path)/.cache/uv"])
        #expect(failures.map(\.path) == [locked])
        #expect(!home.exists(".cache/uv/other"))
    }

    @Test(arguments: [
        "", "/", "/Library/Caches", "/Library", "/documents", "/.claude/projects", "/.claude",
        "/.cache", "/.cache/huggingface", "/.npm/../Documents", "/.ssh", "/.npm/_cacache/",
    ])
    func refusesUnsafePaths(suffix: String) throws {
        for folder in ["Documents", ".cache/huggingface", ".claude/projects", ".npm/_cacache", ".ssh", "Library/Caches"] {
            try home.file("\(folder)/keep")
        }
        #expect(Cleaner(home: home.path).clear([home.path + suffix]).count == 1)
        #expect(home.exists("Documents/keep") && home.exists(".claude/projects/keep") && home.exists(".ssh/keep"))
    }

    @Test func refusesPathsOutsideHomeAndThroughLinks() throws {
        let outside = try FakeHome()
        try outside.file("data/keep")
        try FileManager.default.createSymbolicLink(
            atPath: "\(home.path)/.npm", withDestinationPath: outside.path)
        let cleaner = Cleaner(home: home.path)
        #expect(cleaner.clear(["\(outside.path)/data", "\(home.path)/.npm/data"]).count == 2)
        #expect(outside.exists("data/keep"))
    }

    @Test func missingFolderIsNotAFailure() {
        #expect(Cleaner(home: home.path).clear(["\(home.path)/.npm/_cacache"]).isEmpty)
    }
}

@Suite struct DiskUsageTests {
    @Test func countsHardLinksOnceAndIgnoresSymlinkTargets() throws {
        let home = try FakeHome()
        let big = try home.file("outside/big", bytes: 5_000_000)
        let original = try home.file("cache/a", bytes: 1_000_000)
        try FileManager.default.linkItem(atPath: original, toPath: "\(home.path)/cache/b")
        try FileManager.default.createSymbolicLink(atPath: "\(home.path)/cache/c", withDestinationPath: big)
        let size = DiskUsage.bytes(of: ["\(home.path)/cache"])
        #expect(size >= 1_000_000 && size < 1_200_000)
    }
}
