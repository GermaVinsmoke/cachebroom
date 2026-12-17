import CacheCore
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--list") {
            printCaches()
            return
        }
        #if DEBUG
        if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
            Snapshot.run(directory: arguments[flag + 1])
            return
        }
        #endif
        CacheBroomApp.main()
    }

    /// `CacheBroom --list` prints what the app would show. It never deletes anything.
    private static func printCaches() {
        let rows = Catalog().discover().map { group in
            (group, group.items.map { ($0, DiskUsage.bytes(of: $0.paths)) })
        }.sorted { $0.1.reduce(0) { $0 + $1.1 } > $1.1.reduce(0) { $0 + $1.1 } }

        for (group, items) in rows {
            let total = items.reduce(0) { $0 + $1.1 }
            guard total > 0 else { continue }
            print("\(group.name)  \(total.fileSize)")
            for (item, size) in items.sorted(by: { $0.1 > $1.1 }) where size > 0 {
                print("    \(item.name)  \(size.fileSize)\(item.safety == .care ? "  [read first]" : "")")
                item.paths.forEach { print("        \($0)") }
            }
        }
    }
}

struct CacheBroomApp: App {
    @State private var store = CacheStore.started()
    @AppStorage("showSizeInMenuBar") private var showSize = true

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store)
        } label: {
            Image(nsImage: BroomIcon.image)
                .accessibilityLabel("CacheBroom")
            if showSize, store.total > 0 {
                Text(store.total.shortFileSize)
            }
        }
        .menuBarExtraStyle(.window)
    }
}

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file)) }

    /// Whole gigabytes where possible. Menu bar space is scarce, and macOS hides items that do not
    /// fit beside the notch.
    var shortFileSize: String {
        self < 1_000_000_000 ? fileSize : "\((Double(self) / 1_000_000_000).formatted(.number.precision(.fractionLength(0)))) GB"
    }
}
