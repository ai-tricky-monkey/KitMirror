import SwiftUI
import Observation
import AppKit
import UserNotifications

struct Item: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let count: Int
    var kind: String {
        if id.hasPrefix("skill:") { return "Skills" }
        if id.hasPrefix("profile:") { return "Profiles" }
        if id.hasPrefix("settings:") || id == "tools" { return "软件清单" }
        return "应用"
    }
    var icon: String {
        switch id {
        case "accounts": return "key.fill"
        case "shell": return "terminal.fill"
        case "tools": return "shippingbox.fill"
        case "agents": return "point.3.connected.trianglepath.dotted"
        case "codex": return "chevron.left.forwardslash.chevron.right"
        case "peaceclaude": return "shield.lefthalf.filled"
        case "claude": return "sun.max.fill"
        case "gemini": return "sparkle"
        default: return kind == "Skills" ? "puzzlepiece.extension.fill" : "person.crop.square"
        }
    }
}

struct Change: Codable, Identifiable {
    let path: String
    let state: String
    let id: String
    let can_upload, can_download: Bool?
    var needsChoice: Bool { ["conflict", "removed_cloud"].contains(state) }
    var title: String {
        ["conflict": "本机与云端有冲突", "upload": "待推送", "download": "待拉取",
         "removed_cloud": "云端已删除", "removed_local": "本地已删除",
         "skipped": "已跳过这一版"][state] ?? state
    }
}

struct Activity: Codable {
    let action: String
    let time: Int
    let count: Int
    let version: String
    let event_failed: Bool?
}

struct Snapshot: Codable {
    var configured = false
    var catalog: [Item] = []
    var selected: [String] = []
    var approved: [String] = []
    var upload: [String] = []
    var download: [String] = []
    var local_files: [String] = []
    var remote_files: [String] = []
    var remote_software: [String] = []
    var known: [String] = []
    var options: [String:[String]] = [:]
    var associations: [String:String] = [:]
    var github_login = ""
    var check_accounts = false
    var remote_versions: [String:String] = [:]
    var events: [Activity] = []
    var pending: [Change] = []
    var remote = ""
    var id = ""
    var members: [String] = []
    var owner = false
    var interval = 0
    var last = ""
    var share_events = false
    var initialDirection: Direction {
        guard configured, !last.isEmpty, upload.isEmpty else { return .upload }
        return !owner || !download.isEmpty ? .download : .upload
    }
    var conflicts: [Change] { pending.filter(\.needsChoice) }
    var outgoing: [Change] { pending.filter { ["upload","removed_local"].contains($0.state) } }
}

struct LocalFiles: Identifiable {
    let id = UUID()
    let keys: [String]
    let path: String?
    let remote: Bool
}

struct Review: Codable, Identifiable {
    let review: String
    let remote: String
    let rows: [Change]
    let groups: [String]
    let devices: [String]
    let checks: [FileCheck]
    let applications: [AppVersion]
    let conflicts: Int?
    var id: String { review }
}

private struct Reply: Codable {
    var error: String?
    var card: String?
    var id: String?
    var restored: Int?
}

enum Command {
    static func process(_ args: [String]) throws -> Process {
        guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        let tool = resources.appendingPathComponent("script/peacerelay")
        let p = Process()
        p.executableURL = tool
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        let home = env["HOME"] ?? NSHomeDirectory()
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + home + "/.local/bin:" + home + "/.agents/bin"
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        return p
    }

    static func run(_ args: [String]) throws -> Data {
        let p = try process(args)
        let output = Pipe()
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 && (try? JSONDecoder().decode(Reply.self, from: data).error) == nil {
            throw CocoaError(.executableRuntimeMismatch)
        }
        return data
    }
}

@MainActor @Observable final class Model {
    private var currentScope = IndexedScope(Snapshot())
    var catalog: ScopeCatalog { currentScope.catalog }
    let preferences = ScopePreferences()
    let icons = ApplicationIcons()
    let setup = SetupDraft()
    var snapshot: Snapshot {
        get { currentScope.snapshot }
        set { currentScope = IndexedScope(newValue, replacing: currentScope) }
    }
    var packages: [String: [String]] = [:]
    var uploads: Set<String> = []
    var downloads: Set<String> = []
    var direction = Direction.upload {
        didSet { if direction != oldValue && !banner.isEmpty { banner = "" } }
    }
    var scopeTab = "应用"
    private(set) var localPackages = Set<String>()
    var inventory: [String:[String]] = [:] {
        didSet { localPackages = ScopeCatalog.packages(inventory) }
    }
    var scanning = false
    var scanStep = ""
    var scanIssue = ""
    var lastScan: Date?
    var browsingCloud: Bool { direction == .download && snapshot.configured && !snapshot.last.isEmpty }
    var filterKey: String { direction.rawValue + "/" + scopeTab }
    var scopeTitle: String { scopeTab == "应用" ? "应用配置" : scopeTab }
    var findRequest = 0
    var previewFindRequest = 0
    var softwareSearch = ""
    var installedVersions: [String:String] = [:]
    var reviewDirection = Direction.upload
    var report: Verification?
    var stage: TransferStage?
    var github: GitHubList?
    var loginCode = ""
    var loggingIn = false
    var deviceID = ""
    @ObservationIgnored var loginTask: Process?
    var selection: Set<String> {
        get { direction == .upload ? uploads : downloads }
        set { if direction == .upload { uploads = newValue } else { downloads = newValue } }
    }
    var section = "概览" {
        didSet { if section != oldValue && !banner.isEmpty { banner = "" } }
    }
    var busy = false
    var error = ""
    var banner = ""
    var card = ""
    var review: Review?
    var localFiles: LocalFiles?
    var liveInventory = false
    var loaded = false
    @ObservationIgnored private var lastCheck = Date()
    @ObservationIgnored private var lastNotice = ""
    @ObservationIgnored private var ticking: Timer?
    @ObservationIgnored private var autoIncluded: [Direction:Set<String>] = [:]
    private(set) var savingScope = false
    private var history: [Direction: ScopeHistory] = [:]
    var canUndo: Bool { canEditScope && history[direction]?.past.isEmpty == false }
    var canRedo: Bool { canEditScope && history[direction]?.future.isEmpty == false }
    private var draft: ScopeDraft {
        get { ScopeDraft(ids: selection, linked: autoIncluded[direction] ?? []) }
        set { selection = newValue.ids; autoIncluded[direction] = newValue.linked }
    }

    private func record(_ previous: ScopeDraft) {
        guard previous != draft else { return }
        history[direction, default: ScopeHistory()].remember(previous)
        banner = ""
    }

    func undoSelection() {
        guard canUndo, let previous = history[direction]?.past.popLast() else { return }
        history[direction]?.future.append(draft)
        draft = previous
        banner = ""
    }

    func redoSelection() {
        guard canRedo, let next = history[direction]?.future.popLast() else { return }
        history[direction]?.past.append(draft)
        draft = next
        banner = ""
    }

    var draftDescription: String? {
        switch (uploads != catalog.savedUploads, downloads != catalog.savedDownloads) {
        case (true, true): return "上传和下载范围尚未保存"
        case (true, false): return "上传范围尚未保存"
        case (false, true): return "下载范围尚未保存"
        case (false, false): return nil
        }
    }
    var dirty: Bool { draftDescription != nil }

    // Keep the last report available on the results page. On a scope page,
    // only a report for that direction can describe the selected files.
    var badgeReport: Verification? {
        guard !dirty, let report, section != "同步范围" || report.direction == direction else { return nil }
        return report
    }
    var canEditScope: Bool { loaded && (!busy || savingScope) && !loggingIn && localFiles == nil && review == nil }

    func changeGroup(_ key: String, active: Bool) {
        guard canEditScope else { return }
        let before = draft
        defer { record(before) }
        if active {
            selection.subtract((snapshot.options[key] ?? []).map { "file:" + $0 })
        }
        apply([key], add: active)
    }

    func changeFile(_ path: String, in key: String, active: Bool) {
        guard canEditScope else { return }
        let before = draft
        defer { record(before) }
        let paths = browsingCloud ? catalog.cloud : catalog.local
        let children = snapshot.options[key] ?? []
        var ids = selection
        if ids.remove(key) != nil {
            for child in children where paths.contains(child) { ids.insert("file:" + child) }
        }
        if active { ids.insert("file:" + path) } else { ids.remove("file:" + path) }
        selection = ids
        if !active && !children.contains(where: { ids.contains("file:" + $0) }) {
            apply([key], add: false)
        }
    }

    func linkedApp(_ id: String) -> String? {
        guard id.hasPrefix("package:formula/") || id.hasPrefix("package:cask/"),
              let name = id.split(separator: "/").last else { return nil }
        return snapshot.associations[String(name)]
    }

    func appVersions(_ app: String, remote: Bool) -> String {
        let versions = remote ? snapshot.remote_versions : installedVersions
        let names = [(app, app == "peaceclaude" ? "桌面端" : "CLI"), (app + "-desktop", "桌面端")]
        return names.compactMap { id, title -> String? in
            guard let value = versions[id] else { return nil }
            return title + " " + (value == "unknown" ? "版本待核对" : value)
        }.joined(separator: "  ·  ")
    }

    func choose(_ keys: [String], add: Bool) {
        guard canEditScope else { return }
        let before = draft
        apply(keys, add: add)
        record(before)
    }

    private func apply(_ keys: [String], add: Bool) {
        var ids = selection
        var linked = autoIncluded[direction, default: []]
        linked.subtract(keys)
        if add {
            ids.formUnion(keys)
            for key in keys {
                if let app = linkedApp(key), !(snapshot.options[app] ?? []).contains(where: { ids.contains("file:" + $0) }) {
                    if ids.insert(app).inserted { linked.insert(app) }
                }
            }
        } else {
            ids.subtract(keys)
            let removed = Set(keys)
            for key in keys {
                for path in snapshot.options[key] ?? [] { ids.remove("file:" + path) }
            }
            ids = ids.filter { key in
                guard let app = linkedApp(key) else { return true }
                return !removed.contains(app)
            }
            // Undo only groups brought in by this draft. A saved choice or a
            // manually narrowed set of files remains an independent selection.
            let remaining = Set(ids.compactMap(linkedApp))
            for app in Set(keys.compactMap(linkedApp)).subtracting(remaining) {
                if linked.remove(app) != nil { ids.remove(app) }
            }
        }
        autoIncluded[direction] = linked.intersection(ids)
        selection = ids
    }

    func restoreSelections() {
        guard !savingScope else { return }
        history = [:]
        autoIncluded = [:]
        uploads = catalog.savedUploads
        downloads = catalog.savedDownloads
        banner = ""
    }

    // The engine runs asynchronously. Only replace an unchanged draft with
    // its normalized response. Edits made during a save remain in the editor.
    func acceptSavedScope(_ state: IndexedScope, submitted: ScopeSubmission) {
        currentScope = state
        if uploads == submitted.upload { uploads = catalog.savedUploads }
        if downloads == submitted.download { downloads = catalog.savedDownloads }
        for flow in Direction.allCases {
            let saved = flow == .upload ? catalog.savedUploads : catalog.savedDownloads
            autoIncluded[flow]?.subtract(saved)
            history[flow]?.committed(saved)
        }
    }

    func saveScope() {
        guard canEditScope, dirty, !busy else { return }
        run(["scope", "--upload"] + uploads.sorted() + ["--download"] + downloads.sorted(),
            success: "已保存到这台 Mac，尚未传输文件")
    }

    func prepare(_ flow: Direction) {
        guard !dirty, !busy, !loggingIn, localFiles == nil, review == nil else { return }
        if !snapshot.configured { section = "设备与设置"; return }
        guard !(flow == .upload ? uploads : downloads).isEmpty else {
            openRange(flow)
            banner = "请先选择并保存" + flow.title + "范围。"
            return
        }
        reviewDirection = flow
        run([flow.cmd])
    }

    func openRange(_ flow: Direction, tab: String = "应用", focus: String? = nil) {
        direction = flow
        scopeTab = tab
        if let key = focus {
            var filter = ScopeFilter()
            filter.search = catalog.titles[key] ?? ""
            filter.expanded = [key]
            preferences[filterKey] = filter
        }
        section = "同步范围"
    }

    func adjustReviewScope() {
        guard review != nil else { return }
        review = nil
        openRange(reviewDirection, tab: scopeTab)
    }

    func inspect(_ keys: [String], path: String? = nil) {
        guard !busy, !loggingIn, localFiles == nil, review == nil else { return }
        localFiles = LocalFiles(keys: keys, path: path, remote: browsingCloud)
    }

    init(start: Bool = true) {
        guard start else { return }
        ticking = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        run(["status"])
    }

    func tick() {
        let interval = snapshot.interval
        if interval > 0 && !snapshot.download.isEmpty && !busy && !dirty && review == nil && localFiles == nil &&
            Date().timeIntervalSince(lastCheck) >= Double(interval * 60) {
            lastCheck = Date()
            run(["pull"], success: "已完成定时拉取")
        }
    }

    private func notify(_ message: String) {
        guard !message.isEmpty, message != lastNotice else { return }
        lastNotice = message
        let content = UNMutableNotificationContent()
        content.title = "PeaceRelay"
        content.body = message
        let request = UNNotificationRequest(identifier: "peacerelay-inbox", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    func setInterval(_ value: Int) {
        if value > 0 {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        run(["interval", String(value)], success: "已保存拉取频率")
    }

    private func refresh() async throws {
        let latest = try await Task.detached { try Command.run(["status"]) }.value
        currentScope = try await IndexedScope.decode(latest, replacing: currentScope)
    }

    private func recheck(_ flow: Direction, openResult: Bool) async throws {
        stage?.completed = 2
        stage?.title = "重新读取两端文件，核验配置和版本"
        let check = try await Task.detached { try Command.run(["verify", flow.rawValue]) }.value
        let decoder = JSONDecoder()
        if let err = try decoder.decode(Reply.self, from: check).error {
            error = "操作已结束，核验未通过。" + err
            return
        }
        let result = try decoder.decode(Verification.self, from: check)
        try await refresh()
        report = result
        stage?.completed = 3
        if openResult { section = "核验结果" }
    }

    func run(_ args: [String], success: String = "") {
        guard !busy && !loggingIn else { return }
        busy = true
        error = ""
        banner = ""
        let first = args.first ?? ""
        let submission = first == "scope" ? ScopeSubmission(upload: uploads, download: downloads) : nil
        savingScope = submission != nil
        let transfer: Direction? = first == "push" ? .upload : (first == "pull" ? .download : nil)
        if let flow = transfer {
            report = nil
            stage = TransferStage(direction: flow, completed: 1, title: flow == .upload ? "加密并上传已确认的变更" : "检查云端、备份并应用配置")
        } else if first == "install-version" {
            report = nil
            stage = TransferStage(direction: .download, completed: 1, title: "核对来源并安装指定版本")
        } else if ["scope", "resolve", "install", "inventory", "plan", "verify", "restore", "account-check", "preview", "download-preview", "pair", "revoke"].contains(first) {
            report = nil
        }
        Task {
            defer { savingScope = false; busy = false; stage = nil }
            do {
                let data = try await Task.detached { try Command.run(args) }.value
                let decoder = JSONDecoder()
                let reply = try decoder.decode(Reply.self, from: data)
                if let err = reply.error {
                    error = err
                    if ["push", "preview", "pull", "resolve", "download-preview"].contains(first) {
                        section = "消息中心"
                        try? await refresh()
                        notify("同步需要处理，请打开消息中心。")
                    }
                    return
                }
                if let code = reply.card { card = code; deviceID = reply.id ?? "" }
                else if first == "repositories" || first == "create-private" {
                    var list = try decoder.decode(GitHubList.self, from: data)
                    if let created = list.created {
                        list.repositories = [created] + (github?.repositories ?? [])
                    }
                    github = list
                } else if first == "verify" {
                    report = try decoder.decode(Verification.self, from: data)
                    section = "核验结果"
                    try await refresh()
                } else if first == "preview" || first == "download-preview" {
                    reviewDirection = first == "preview" ? .upload : .download
                    let nextReview = try decoder.decode(Review.self, from: data)
                    try await refresh()
                    review = nextReview
                }
                else if first == "packages" {
                    liveInventory = false
                    packages = try decoder.decode([String:[String]].self, from: data)
                } else if first == "install-version" {
                    try await recheck(.download, openResult: true)
                } else if first == "restore" || first == "inventory" || first == "install" {
                    if first == "inventory" {
                        liveInventory = false
                        let list = try await Task.detached { try Command.run(["packages"]) }.value
                        packages = try decoder.decode([String:[String]].self, from: list)
                    }
                    try await refresh()
                } else {
                    let state = try await IndexedScope.decode(data, replacing: currentScope)
                    if let submission {
                        acceptSavedScope(state, submitted: submission)
                    } else {
                        currentScope = state
                    }
                    if !loaded && first == "status" && section == "概览" {
                        direction = snapshot.initialDirection
                    }
                    if !loaded || ["select", "resolve", "init"].contains(first) { restoreSelections() }
                    if first == "pull" { lastCheck = Date() }
                    if !snapshot.conflicts.isEmpty { notify("有 \(snapshot.conflicts.count) 项冲突待你处理。") }
                    else { lastNotice = "" }
                    if first == "init" { openRange(snapshot.owner ? .upload : .download) }
                    if let flow = transfer {
                        try await recheck(flow, openResult: first == "push" || args.contains("--confirm"))
                    }
                }
                loaded = true
                if error.isEmpty {
                    if submission != nil && dirty {
                        banner = "上一次选择已保存，刚才的更改仍待保存"
                        return
                    }
                    banner = ((transfer != nil || first == "install-version") && report?.complete == false)
                        ? "操作已完成，仍有项目需要核对" : success
                }
            } catch {
                self.error = "无法启动同步引擎或读取结果，请检查命令行工具和安装包。"
            }
        }
    }
}
