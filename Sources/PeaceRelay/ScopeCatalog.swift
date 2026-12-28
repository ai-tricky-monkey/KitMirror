import Foundation
import Observation

enum ScopeFileSummary {
    static func label(files: [String], available: Set<String>, selected: [String]) -> String {
        let count = files.filter(available.contains).count
        guard !selected.isEmpty else { return count == 0 ? "配置缺失" : "\(count) 个文件" }
        let missing = selected.filter { !available.contains($0) }.count
        if missing > 0 { return "已选 \(selected.count) · 缺失 \(missing)" }
        return "已选 \(selected.count) / \(count)"
    }
}

/// Publish the index and the snapshot as a single coherent value. Building a
/// fresh index can involve thousands of localized comparisons.
struct IndexedScope {
    let snapshot: Snapshot
    let catalog: ScopeCatalog

    init(_ snapshot: Snapshot, replacing previous: IndexedScope? = nil) {
        self.snapshot = snapshot
        let unchanged = previous?.snapshot.catalog == snapshot.catalog
        catalog = ScopeCatalog(snapshot, reusing: unchanged ? previous?.catalog : nil)
    }

    static func decode(_ data: Data, replacing previous: IndexedScope) async throws -> IndexedScope {
        try await Task.detached(priority: .userInitiated) {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            return IndexedScope(snapshot, replacing: previous)
        }.value
    }
}

/// Build natural ordering and membership sets once per snapshot, not on a keystroke.
struct ScopeCatalog {
    let byKind: [String: [Item]]
    let titles: [String: String]
    let searchNames: [String: String]
    let local: Set<String>
    let cloud: Set<String>
    let known: Set<String>
    let remotePackages: Set<String>
    let savedUploads: Set<String>
    let savedDownloads: Set<String>

    init(_ snapshot: Snapshot, reusing previous: ScopeCatalog? = nil) {
        if let previous {
            byKind = previous.byKind
            titles = previous.titles
            searchNames = previous.searchNames
        } else {
            let order = ["claude", "codex", "gemini", "peaceclaude", "agents", "shell", "accounts"]
            var groups = Dictionary(grouping: snapshot.catalog, by: \.kind)
            for key in groups.keys {
                groups[key]?.sort { a, b in
                    if key == "应用" {
                        let x = order.firstIndex(of: a.id) ?? order.count
                        let y = order.firstIndex(of: b.id) ?? order.count
                        if x != y { return x < y }
                    }
                    return a.title.localizedStandardCompare(b.title) == .orderedAscending
                }
            }
            byKind = groups
            titles = Dictionary(snapshot.catalog.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            searchNames = titles.mapValues { $0.lowercased() }
        }
        local = Set(snapshot.local_files)
        cloud = Set(snapshot.remote_files)
        known = Set(snapshot.known)
        remotePackages = Set(snapshot.remote_software)
        savedUploads = Set(snapshot.upload)
        savedDownloads = Set(snapshot.download)
    }

    static let apps = Set(["claude", "codex", "gemini", "peaceclaude"])
    static let labels = ["全部":"全部来源", "应用":"应用与配置", "formula":"Homebrew 工具",
                         "cask":"Homebrew 应用", "codex":"Codex 插件", "claude":"Claude 插件", "gemini":"Gemini 扩展"]
    static let softwareKinds = ["全部", "应用", "formula", "cask", "codex", "claude", "gemini"]

    static func packages(_ inventory: [String: [String]]) -> Set<String> {
        Set(inventory.flatMap { kind, names in names.map { "package:" + kind + "/" + $0 } })
    }
}

struct ScopeFilter: Equatable {
    var search = ""
    var prefix = true
    var selectedOnly = false
    var category = "全部"
    var expanded: Set<String> = []
    func sameQuery(as other: Self) -> Bool {
        search == other.search && prefix == other.prefix && selectedOnly == other.selectedOnly && category == other.category
    }
    var hasFilters: Bool { !search.isEmpty || selectedOnly || category != "全部" }

    mutating func clear() {
        search = ""
        selectedOnly = false
        category = "全部"
    }
}

/// Each direction and category has its own in-memory filter. A preview or
/// sidebar detour never commits a draft, changes its direction or loses a search.
@Observable final class ScopePreferences {
    private var filters: [String: ScopeFilter] = [:]
    @ObservationIgnored private var positions: [String: ScopePosition] = [:]

    func position(for key: String) -> ScopePosition {
        if let value = positions[key] { return value }
        let value = ScopePosition()
        positions[key] = value
        return value
    }

    subscript(_ key: String) -> ScopeFilter {
        get { filters[key] ?? ScopeFilter() }
        set {
            let old = filters[key] ?? ScopeFilter()
            guard old != newValue else { return }
            if !old.sameQuery(as: newValue) { positions[key]?.top = nil }
            filters[key] = newValue
        }
    }
}

/// The scrolling binding doesn't invalidate the filter or the enclosing page.
@Observable final class ScopePosition {
    var top: String?
}

struct ScopeResults {
    var groups: [Item] = []
    var packages: [String] = []
    let ids: [String]
    let unchecked: [String]
    var checkedCount: Int { ids.count - unchecked.count }

    @MainActor init(_ model: Model, filter: ScopeFilter) {
        let index = model.catalog
        let tab = model.scopeTab
        let selected = model.selection
        let remote = model.browsingCloud
        let paths = remote ? index.cloud : index.local
        let term = filter.search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let prefix = tab == "Skills" && filter.prefix
        func matches(_ name: String) -> Bool {
            guard !term.isEmpty else { return true }
            return prefix ? name.hasPrefix(term) : name.contains(term)
        }
        let options = model.snapshot.options
        func isSelected(_ id: String) -> Bool {
            selected.contains(id) || (options[id]?.contains { selected.contains("file:" + $0) } ?? false)
        }
        if tab == "软件清单" {
            if ["全部", "应用"].contains(filter.category) {
                groups = (index.byKind["应用"] ?? []).filter { app in
                    guard ScopeCatalog.apps.contains(app.id), matches(index.searchNames[app.id] ?? "") else { return false }
                    if isSelected(app.id) { return true }
                    return !filter.selectedOnly && (!model.appVersions(app.id, remote: remote).isEmpty ||
                        (options[app.id] ?? []).contains(where: paths.contains))
                }
            }
            let pool = remote ? index.remotePackages : model.localPackages
            let choices = pool.union(selected.filter { $0.hasPrefix("package:") })
            packages = choices.filter { id in
                (filter.category == "全部" || id.hasPrefix("package:" + filter.category + "/"))
                    && (!filter.selectedOnly || selected.contains(id))
                    && matches(id.dropFirst(8).lowercased())
            }.sorted()
        } else {
            groups = (index.byKind[tab] ?? []).filter { item in
                guard matches(index.searchNames[item.id] ?? "") else { return false }
                if isSelected(item.id) { return true }
                if filter.selectedOnly { return false }
                return tab == "应用" || (remote ? index.known.contains(item.id) : item.count > 0)
            }
        }
        ids = groups.map(\.id) + packages
        unchecked = ids.filter { !isSelected($0) }
    }
}
