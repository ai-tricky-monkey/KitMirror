import SwiftUI
import AppKit
import UserNotifications

struct Item: Codable, Identifiable {
    let id: String
    let title: String
    let count: Int
    var kind: String {
        if id.hasPrefix("skill:") { return "Skills" }
        if id.hasPrefix("profile:") { return "Profiles" }
        return "应用"
    }
    var icon: String {
        switch id {
        case "accounts": return "key.fill"
        case "shell": return "terminal.fill"
        case "tools": return "shippingbox.fill"
        case "agents": return "point.3.connected.trianglepath.dotted"
        case "codex": return "chevron.left.forwardslash.chevron.right"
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
    var needsChoice: Bool { ["conflict", "removed_cloud"].contains(state) }
    var title: String {
        ["conflict": "两端均有修改", "upload": "待推送", "download": "待拉取",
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
    var events: [Activity] = []
    var pending: [Change] = []
    var remote = ""
    var id = ""
    var members: [String] = []
    var owner = false
    var interval = 0
    var last = ""
    var share_events = false
    var conflicts: [Change] { pending.filter(\.needsChoice) }
    var outgoing: [Change] { pending.filter { ["upload","removed_local"].contains($0.state) } }
}

struct LocalFiles: Codable, Identifiable {
    let paths: [String]
    var id: String { "local" }
}

struct Review: Codable, Identifiable {
    let review: String
    let remote: String
    let rows: [Change]
    let groups: [String]
    let devices: [String]
    var id: String { review }
}

private struct Reply: Codable {
    var error: String?
    var card: String?
    var restored: Int?
}

enum Command {
    static func run(_ args: [String]) throws -> Data {
        guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        let tool = resources.appendingPathComponent("script/kitmirror")
        let p = Process()
        p.executableURL = tool
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        let home = env["HOME"] ?? NSHomeDirectory()
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + home + "/.local/bin:" + home + "/.agents/bin"
        p.environment = env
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

@MainActor final class Model: ObservableObject {
    @Published var snapshot = Snapshot()
    @Published var packages: [String: [String]] = [:]
    @Published var selection: Set<String> = []
    @Published var section = "概览"
    @Published var busy = false
    @Published var error = ""
    @Published var banner = ""
    @Published var card = ""
    @Published var review: Review?
    @Published var localFiles: LocalFiles?
    @Published var liveInventory = false
    @Published var loaded = false
    private var lastCheck = Date()
    private var lastNotice = ""
    private var ticking: Timer?
    var dirty: Bool { selection != Set(snapshot.selected) }

    init() {
        ticking = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        run(["status"])
    }

    func tick() {
        let interval = snapshot.interval
        if interval > 0 && !busy && !dirty && review == nil &&
            Date().timeIntervalSince(lastCheck) >= Double(interval * 60) {
            lastCheck = Date()
            run(["pull"], success: "已完成定时拉取")
        }
    }

    private func notify(_ message: String) {
        guard !message.isEmpty, message != lastNotice else { return }
        lastNotice = message
        let content = UNMutableNotificationContent()
        content.title = "KitMirror"
        content.body = message
        let request = UNNotificationRequest(identifier: "kitmirror-inbox", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    func setInterval(_ value: Int) {
        if value > 0 {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        run(["interval", String(value)], success: "已保存拉取频率")
    }

    func run(_ args: [String], success: String = "") {
        guard !busy else { return }
        busy = true
        error = ""
        banner = ""
        let first = args.first ?? ""
        Task {
            defer { busy = false }
            do {
                let data = try await Task.detached { try Command.run(args) }.value
                let decoder = JSONDecoder()
                let reply = try decoder.decode(Reply.self, from: data)
                if let err = reply.error {
                    error = err
                    if ["push", "preview", "pull", "resolve"].contains(first) {
                        section = "消息中心"
                        if let latest = try? await Task.detached(operation: { try Command.run(["status"]) }).value,
                           let state = try? decoder.decode(Snapshot.self, from: latest) { snapshot = state }
                        notify("同步需要处理，请打开消息中心。")
                    }
                    return
                }
                if let code = reply.card { card = code }
                else if first == "preview" { review = try decoder.decode(Review.self, from: data) }
                else if first == "inspect" {
                    localFiles = try decoder.decode(LocalFiles.self, from: data)
                } else if first == "packages" || first == "inventory-preview" {
                    liveInventory = first == "inventory-preview"
                    packages = try decoder.decode([String:[String]].self, from: data)
                } else if first == "restore" || first == "inventory" || first == "install" {
                    if first == "inventory" {
                        liveInventory = false
                        let list = try await Task.detached { try Command.run(["packages"]) }.value
                        packages = try decoder.decode([String:[String]].self, from: list)
                    }
                    let latest = try await Task.detached { try Command.run(["status"]) }.value
                    snapshot = try decoder.decode(Snapshot.self, from: latest)
                } else {
                    snapshot = try decoder.decode(Snapshot.self, from: data)
                    if !loaded || ["select", "resolve"].contains(first) {
                        selection = Set(snapshot.selected)
                    }
                    if first == "pull" { lastCheck = Date() }
                    if !snapshot.conflicts.isEmpty { notify("有 \(snapshot.conflicts.count) 项冲突待你处理。") }
                    else { lastNotice = "" }
                    if first == "init" { section = "同步范围" }
                }
                loaded = true
                banner = success
            } catch {
                self.error = "无法启动同步引擎或读取结果，请检查命令行工具和安装包。"
            }
        }
    }
}
