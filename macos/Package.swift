// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CacheBroom",
    platforms: [.macOS(.v14)],
    targets: [
        // catalog.json is a link to the copy at the top of the repository, which both apps share.
        .target(name: "CacheCore", resources: [.embedInCode("catalog.json")]),
        .executableTarget(name: "CacheBroom", dependencies: ["CacheCore"]),
        .testTarget(name: "CacheBroomTests", dependencies: ["CacheCore", "CacheBroom"]),
    ]
)
