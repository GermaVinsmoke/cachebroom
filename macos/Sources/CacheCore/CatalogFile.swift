import Foundation

/// The parts of the shared catalog.json that apply to macOS.
struct CatalogFile: Decodable {
    struct Group: Decodable {
        let name: String
        let icon: String
        let apps: PerPlatform?
        let items: [Item]
    }

    struct Item: Decodable {
        let name: String
        let safety: Safety
        let note: String?
        let paths: PerPlatform?
        /// Data folders of Chromium-based apps, which all use the same cache folder names.
        let chromium: PerPlatform?
    }

    struct Chromium: Decodable {
        struct Roots: Decodable { let macos: String }
        let roots: Roots
        let folders: [String]
    }

    struct Discovery: Decodable {
        let roots: PerPlatform
        let ignore: PerPlatform
    }

    struct PerPlatform: Decodable {
        let macos: [String]?
    }

    struct Protected: Decodable {
        let all: [String]
        let macos: [String]
    }

    let groups: [Group]
    let chromium: Chromium
    let discovery: Discovery
    let protected: Protected

    /// Built into the program, and decoded by the tests, so a failure here is a build mistake.
    static let shared: CatalogFile = {
        do {
            return try JSONDecoder().decode(CatalogFile.self, from: Data(PackageResources.catalog_json))
        } catch {
            fatalError("catalog.json is not valid: \(error)")
        }
    }()

    /// Home-relative patterns of an item on macOS.
    func patterns(of item: Item) -> [String] {
        (item.paths?.macos ?? []) + (item.chromium?.macos ?? []).flatMap(chromiumPatterns)
    }

    func chromiumPatterns(_ folder: String) -> [String] {
        chromium.folders.map { "\(chromium.roots.macos)/\(folder)/\($0)" }
    }
}
