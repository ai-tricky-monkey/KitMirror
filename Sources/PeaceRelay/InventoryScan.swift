import Foundation

/// This pipe is independent of the state-changing command queue. Each line
/// contains only package names or public version strings from one local source.
struct InventoryChunk: Decodable, Sendable {
    let stage: String
    let packages: [String: [String]]?
    let versions: [String: String]?
    let unavailable: Bool?
}

enum InventoryScan {
    static func read(
        deliver: @Sendable (InventoryChunk) async -> Void
    ) async throws {
        let p = try Command.process(["inventory-preview", "--stream"])
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let decoder = JSONDecoder()
        var sources = Set<String>()
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                let chunk = try decoder.decode(InventoryChunk.self, from: Data(line.utf8))
                sources.insert(chunk.stage)
                await deliver(chunk)
            }
        } catch {
            if p.isRunning { p.terminate() }
            throw error
        }
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              sources == ["apps", "plugins", "brew", "claude", "codex", "gemini"] else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}

extension Model {
    func scanSoftware(showInManager: Bool = false) {
        if showInManager {
            liveInventory = true
            packages = inventory
        }
        guard !scanning, !loggingIn else { return }
        scanIssue = ""
        scanStep = "读取应用"
        scanning = true
        Task {
            defer { scanning = false; scanStep = "" }
            do {
                try await InventoryScan.read { chunk in
                    await self.receive(chunk)
                }
                if scanIssue.isEmpty { lastScan = Date() }
            } catch {
                scanIssue = "未能读完软件清单，已保留可用结果。"
            }
        }
    }

    private func receive(_ chunk: InventoryChunk) {
        if chunk.unavailable == true {
            let name = chunk.stage == "brew" ? "Homebrew" : "插件"
            scanIssue += name + " 清单暂不可用。"
            let keys = chunk.stage == "brew" ? ["formula", "cask"] : ["claude", "codex", "gemini"]
            inventory = inventory.filter { !keys.contains($0.key) }
        }
        if let part = chunk.packages {
            inventory.merge(part) { _, latest in latest }
        }
        if liveInventory && (chunk.packages != nil || chunk.unavailable == true) { packages = inventory }
        if let part = chunk.versions {
            var versions = installedVersions
            for (key, value) in part {
                versions[key] = value.isEmpty ? nil : value
            }
            installedVersions = versions
        }
        switch chunk.stage {
        case "apps": scanStep = "读取插件"
        case "plugins": scanStep = "读取 Homebrew"
        default: scanStep = "核对 CLI 版本"
        }
    }
}
