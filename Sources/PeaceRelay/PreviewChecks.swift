import SwiftUI
import AppKit

private struct SmokeTransfer: Decodable {
    let original, state: Snapshot
    let plan: Review
    let uploaded, result: Verification
}

/// Only the packaged demo runner supplies this isolated home and fixture.
/// No real login, repository selection or outgoing transfer is performed.
@MainActor enum PreviewChecks {
    static func run(_ model: Model) {
        Task {
            guard let home = ProcessInfo.processInfo.environment["HOME"],
                  home == ProcessInfo.processInfo.environment["PEACERELAY_UI_FIXTURE"],
                  let data = try? Data(contentsOf: URL(fileURLWithPath: home).appendingPathComponent("PeaceRelay-demo.json")),
                  let demo = try? JSONDecoder().decode(SmokeTransfer.self, from: data),
                  demo.state.remote == "example/PeaceRelay-vault", demo.state.interval == 0,
                  demo.original.remote == demo.state.remote, demo.original.interval == 0,
                  demo.uploaded.complete, !demo.result.complete else { exit(5) }

            await waitUntil { model.loaded && !model.busy && NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) }
            guard !model.snapshot.configured, model.snapshot.catalog.contains(where: { $0.id == "skill:demo" }),
                  let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                  let view = window.contentView else { exit(3) }
            let originalAppearance = window.appearance
            let appAppearance = NSApp.appearance
            let originalFrame = window.frame
            appearance(.aqua, window: window)
            window.setContentSize(NSSize(width: 1080, height: 740))
            await capture(view, home, "preview")
            model.openRange(.upload)
            await capture(view, home, "scope")
            showSampleSoftware(model)
            await capture(view, home, "software")

            model.scanning = true
            model.scanStep = "读取 Homebrew"
            model.preferences[model.filterKey].expanded = ["claude"]
            guard model.canEditScope else { exit(12) }
            model.changeFile(".claude/settings.json", in: "claude", active: false)
            await capture(view, home, "scanning")
            model.scanning = false
            model.scanStep = ""
            model.lastScan = Date()
            model.restoreSelections()
            model.inspect(["claude"])
            await waitUntil { window.sheets.first?.isVisible == true }
            guard let inspector = window.sheets.first?.contentView else { exit(6) }
            await capture(inspector, home, "inspector")
            model.localFiles = nil
            await waitUntil { window.sheets.isEmpty }

            model.openRange(.download, tab: "Skills")
            await capture(view, home, "skills")
            window.setContentSize(NSSize(width: 870, height: 600))
            appearance(.darkAqua, window: window)
            model.preferences[model.filterKey].search = "demo"
            let result = ScopeResults(model, filter: model.preferences[model.filterKey])
            guard result.ids.count == 3 else { exit(13) }
            model.choose(result.ids, add: true)
            guard model.downloads.count == 3, model.uploads.isEmpty else { exit(14) }
            await capture(view, home, "compact")
            model.preferences[model.filterKey].search = "no-match"
            await capture(view, home, "empty")
            model.restoreSelections()
            model.openRange(.upload, tab: "软件清单")
            await capture(view, home, "dark")
            appearance(.aqua, window: window)
            window.setContentSize(NSSize(width: 1080, height: 740))

            model.section = "设备与设置"
            await capture(view, home, "setup")
            model.github = GitHubList(github: GitHubUser(login: "example", id: 1), source: "app",
                                      repositories: [])
            await capture(view, home, "new-repository")
            model.github = GitHubList(github: GitHubUser(login: "example", id: 1), source: "app",
                                      repositories: ["example/drafts", "example/PeaceRelay-vault"])
            await capture(view, home, "repository")
            model.github = nil
            model.snapshot = demo.original
            model.restoreSelections()
            model.section = "核验结果"
            model.report = demo.uploaded
            await capture(view, home, "upload")
            model.snapshot = demo.state
            model.restoreSelections()
            model.report = demo.result
            await capture(view, home, "verification")
            model.openRange(.download, tab: "软件清单")
            window.setContentSize(NSSize(width: 870, height: 600))
            await capture(view, home, "connected")
            window.setContentSize(NSSize(width: 1080, height: 740))
            model.section = "核验结果"
            model.reviewDirection = .download
            model.review = demo.plan
            await waitUntil { window.sheets.first?.isVisible == true }
            guard let sheet = window.sheets.first?.contentView else { exit(6) }
            await capture(sheet, home, "download")
            model.review = nil
            await waitUntil { window.sheets.isEmpty }
            await capture(view, home, "dismissed")
            view.appearance = nil
            window.appearance = originalAppearance
            NSApp.appearance = appAppearance
            window.setFrame(originalFrame, display: false)
            NSApp.terminate(nil)
        }
    }

    private static func showSampleSoftware(_ model: Model) {
        model.openRange(.upload, tab: "软件清单")
        let cask = "package:cask/claude", cli = "package:formula/claude-code"
        guard model.uploads.isEmpty, model.downloads.isEmpty else { exit(8) }
        model.choose([cask, cli], add: true)
        model.choose([cli], add: false)
        guard model.uploads == [cask, "claude"] else { exit(9) }
        model.choose([cask], add: false)
        guard model.uploads.isEmpty else { exit(10) }
        model.choose(["claude"], add: true)
        model.choose([cask], add: true)
        model.choose([cask], add: false)
        guard model.uploads == ["claude"], model.downloads.isEmpty else { exit(11) }
        model.inventory = ["cask":["claude", "example-notes"], "formula":["git", "jq", "tmux"],
                           "codex": ["example/format", "example/design"], "gemini": ["sample"]]
        model.installedVersions = ["claude":"2.3.0", "claude-desktop":"1.0.1", "codex":"1.2.1",
                                   "gemini":"1.3.0", "peaceclaude":"0.4.0"]
        model.lastScan = Date()
    }

    private static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<140 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        exit(7)
    }

    private static func appearance(_ name: NSAppearance.Name, window: NSWindow) {
        let value = NSAppearance(named: name)
        NSApp.appearance = value
        window.appearance = value
        window.contentView?.appearance = value
    }

    private static func capture(_ content: NSView, _ home: String, _ name: String) async {
        try? await Task.sleep(for: .milliseconds(650))
        // Include the window's real toolbar and title area, not just the split view.
        let view = content.superview ?? content
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(4) }
        content.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        let url = URL(fileURLWithPath: home).appendingPathComponent("PeaceRelay-" + name + ".png")
        do {
            guard let png = rep.representation(using: .png, properties: [:]) else { exit(4) }
            try png.write(to: url, options: .withoutOverwriting)
        } catch { exit(4) }
    }
}
