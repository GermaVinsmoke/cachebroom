import CacheCore
import ServiceManagement
import SwiftUI

struct PanelView: View {
    @Bindable var store: CacheStore
    @State private var expanded: Set<CacheGroup.ID>

    init(store: CacheStore, expanded: Set<CacheGroup.ID> = []) {
        self.store = store
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(store: store)
            Divider()
            list
            Divider()
            FooterView(store: store)
        }
        .frame(width: 380, height: 540)
        .task { await store.scanIfStale() }
    }

    @ViewBuilder private var list: some View {
        let groups = store.visibleGroups
        if groups.isEmpty {
            ContentUnavailableView {
                Label {
                    Text(store.isScanning ? "Looking for caches" : "No caches found")
                } icon: {
                    Image(nsImage: BroomIcon.image).resizable().scaledToFit().frame(width: 48, height: 48)
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            let largest = groups.first.map(store.size(of:)) ?? 1
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(groups) { group in
                        GroupRow(store: store, group: group,
                                 share: Double(store.size(of: group)) / Double(max(largest, 1)),
                                 isExpanded: expanded.contains(group.id)) {
                            expanded.formSymmetricDifference([group.id])
                        }
                        if expanded.contains(group.id) {
                            ForEach(store.visibleItems(of: group)) { ItemRow(store: store, item: $0) }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .disabled(store.phase != .browsing)
        }
    }
}

private struct HeaderView: View {
    let store: CacheStore
    @AppStorage("showSizeInMenuBar") private var showSize = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.total.fileSize)
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    status.font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if store.isScanning {
                    ProgressView().controlSize(.small).frame(width: 24, height: 24)
                } else {
                    Button { Task { await store.scan() } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .disabled(store.phase == .clearing)
                    .help("Scan again")
                    .accessibilityLabel("Scan again")
                }
                menu
            }
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(14)
    }

    @ViewBuilder private var status: some View {
        if store.isScanning {
            Text("Scanning caches…")
        } else if let date = store.lastScan {
            TimelineView(.everyMinute) { context in
                if context.date.timeIntervalSince(date) < 60 {
                    Text("in caches, scanned just now")
                } else {
                    Text("in caches, scanned \(date.formatted(.relative(presentation: .numeric)))")
                }
            }
        }
    }

    private var menu: some View {
        Menu {
            Toggle("Show size in menu bar", isOn: $showSize)
            Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
            Divider()
            Button("Quit CacheBroom") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24, height: 24)
        .accessibilityLabel("Settings")
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Could not change the login setting: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if enabled, SMAppService.mainApp.status == .requiresApproval {
            loginError = "Allow CacheBroom in System Settings, under Login Items."
        }
    }
}

private struct GroupRow: View {
    @Bindable var store: CacheStore
    let group: CacheGroup
    let share: Double
    let isExpanded: Bool
    let toggleExpanded: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Toggle(sources: store.visibleItems(of: group).map { $store.selection.contains($0.id) },
                   isOn: \.self) { Text("Select \(group.name)") }
                .toggleStyle(.checkbox)
                .labelsHidden()
            Button(action: toggleExpanded) {
                HStack(spacing: 8) {
                    Image(systemName: group.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(group.name).lineLimit(1)
                            Spacer()
                            Text(store.size(of: group).fileSize)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        ShareBar(share: share)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(group.name), \(store.size(of: group).fileSize)")
            .accessibilityHint(isExpanded ? "Hides details" : "Shows details")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}

private extension CacheGroup {
    /// SF Symbol for the catalog's icon name.
    var symbol: String {
        switch icon {
        case "package": "shippingbox"
        case "tool": "hammer"
        case "browser": "theatermasks"
        case "code": "chevron.left.forwardslash.chevron.right"
        case "model": "brain"
        case "spark": "sparkles"
        case "snow": "snowflake"
        case "branch": "arrow.triangle.branch"
        case "editor": "curlybraces"
        case "globe": "globe"
        case "app": "macwindow"
        case "unknown": "questionmark.folder"
        default: "internaldrive"
        }
    }
}

/// Size relative to the largest group.
private struct ShareBar: View {
    let share: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.quaternary)
            Capsule().fill(Color.accentColor).frame(width: max(3, proxy.size.width * share))
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

private struct ItemRow: View {
    @Bindable var store: CacheStore
    let item: CacheItem

    var body: some View {
        Toggle(isOn: $store.selection.contains(item.id)) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if let note = item.note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Text(store.size(of: item).fileSize).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.leading, 42)
        .padding(.trailing, 32)
        .padding(.vertical, 4)
        .help(item.paths.joined(separator: "\n"))
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(item.paths.map { URL(fileURLWithPath: $0) })
            }
        }
    }
}

private struct FooterView: View {
    let store: CacheStore

    var body: some View {
        Group {
            switch store.phase {
            case .browsing: browsing
            case .confirming: confirming
            case .clearing:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Clearing…")
                    Spacer()
                }
            }
        }
        .padding(14)
    }

    private var browsing: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let outcome = store.outcome { OutcomeView(outcome: outcome, dismiss: store.dismissOutcome) }
            HStack {
                if store.selection.isEmpty {
                    Button("Select safe", action: store.selectSafe)
                        .help("Selects caches that tools rebuild on their own")
                } else {
                    Button("Deselect all") { store.selection = [] }
                }
                Spacer()
                Button(store.selectedItems.isEmpty ? "Clear" : "Clear \(store.selectedSize.fileSize)",
                       action: store.askToClear)
                    .buttonStyle(.borderedProminent)
                    .disabled(store.selectedItems.isEmpty)
            }
        }
    }

    private var confirming: some View {
        let running = store.runningSelectedApps
        let careful = store.selectedItems.filter { $0.safety == .care }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Permanently delete \(store.selectedSize.fileSize) of caches?").font(.headline)
            if !careful.isEmpty {
                warning("Includes \(names(of: careful)). These may be slow or impossible to get back.")
            }
            if !running.isEmpty {
                warning("Quit \(running.formatted(.list(type: .and))) first to avoid glitches.")
            }
            HStack {
                Spacer()
                Button("Cancel", action: store.cancelClear).keyboardShortcut(.cancelAction)
                Button("Delete", role: .destructive) { Task { await store.confirmClear() } }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
        }
    }

    /// The three largest by name, then a count.
    private func names(of items: [CacheItem]) -> String {
        let sorted = items.sorted { store.size(of: $0) > store.size(of: $1) }.map(\.name)
        let rest = sorted.count - 3
        return (sorted.prefix(3) + (rest > 0 ? ["\(rest) more"] : [])).formatted(.list(type: .and))
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(5)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct OutcomeView: View {
    let outcome: CacheStore.Outcome
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cleared \(outcome.freed.fileSize)")
                if let first = outcome.failures.first {
                    Text("\(outcome.failures.count) could not be deleted. First: \(first.path) (\(first.reason))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
        }
    }
}

private extension Binding where Value == Set<CacheItem.ID> {
    /// Whether the set contains `id`, as a two-way flag.
    @MainActor func contains(_ id: CacheItem.ID) -> Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue.contains(id) },
            set: { if $0 { wrappedValue.insert(id) } else { wrappedValue.remove(id) } }
        )
    }
}
