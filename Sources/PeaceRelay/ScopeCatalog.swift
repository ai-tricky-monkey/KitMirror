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

/// Build natural ordering and membership sets once per snapshot, not on a keystroke.
struct ScopeCatalog {
    let byKind: [String: [Item]]
    let titles: [String: String]
    let local: Set<String>
    let cloud: Set<String>
    let known: Set<String>
    let remotePackages: Set<String>
    let savedUploads: Set<String>
    let savedDownloads: Set<String>

    init(_ snapshot: Snapshot) {
        let items = snapshot.catalog.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        byKind = Dictionary(grouping: items, by: \.kind)
        titles = Dictionary(items.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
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

    subscript(_ key: String) -> ScopeFilter {
        get { filters[key] ?? ScopeFilter() }
        set { filters[key] = newValue }
    }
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
            return prefix ? name.lowercased().hasPrefix(term) : name.lowercased().contains(term)
        }
        let options = model.snapshot.options
        func isSelected(_ id: String) -> Bool {
            selected.contains(id) || (options[id]?.contains { selected.contains("file:" + $0) } ?? false)
        }
        if tab == "软件清单" {
            if ["全部", "应用"].contains(filter.category) {
                groups = (index.byKind["应用"] ?? []).filter { app in
                    guard ScopeCatalog.apps.contains(app.id), matches(app.title) else { return false }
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
                    && matches(String(id.dropFirst(8)))
            }.sorted()
        } else {
            groups = (index.byKind[tab] ?? []).filter { item in
                guard matches(item.title) else { return false }
                if isSelected(item.id) { return true }
                if filter.selectedOnly { return false }
                return tab == "应用" || (remote ? index.known.contains(item.id) : item.count > 0)
            }
        }
        ids = groups.map(\.id) + packages
        unchecked = ids.filter { !isSelected($0) }
    }
}
