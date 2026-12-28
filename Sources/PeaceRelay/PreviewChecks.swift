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
    static let enabled = CommandLine.arguments.contains("--peacerelay-smoke")

    static func run(_ model: Model, theme: AppearancePreferences, openSettings: OpenSettingsAction) {
        notice("Main view appeared")
        Task {
            notice("Starting window checks")
            guard let home = ProcessInfo.processInfo.environment["HOME"],
                  home == ProcessInfo.processInfo.environment["PEACERELAY_UI_FIXTURE"],
                  isDisposableHome(home),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: home).appendingPathComponent("PeaceRelay-demo.json")),
                  let demo = try? JSONDecoder().decode(SmokeTransfer.self, from: data),
                  demo.state.remote == "example/PeaceRelay-vault", demo.state.interval == 0,
                  demo.original.remote == demo.state.remote, demo.original.interval == 0,
                  demo.uploaded.complete, !demo.result.complete else { exit(5) }

            notice("Isolated fixture decoded")
            await waitUntil(timeout: 30) { model.loaded || (!model.error.isEmpty && !model.busy) }
            guard model.loaded && model.error.isEmpty else { exit(29) }
            notice("Local scope loaded")
            await waitUntil { NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) }
            guard !model.snapshot.configured, model.snapshot.catalog.contains(where: { $0.id == "skill:demo" }),
                  let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                  let view = window.contentView else { exit(3) }
            let originalFrame = window.frame
            theme.appearance = .light
            await waitUntil { window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }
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
            let selected = model.uploads
            let key = model.filterKey
            let beforeTheme = model.preferences[key]
            openSettings()
            @MainActor func settingsWindow() -> NSWindow? {
                NSApp.windows.first { $0 !== window && $0.isVisible && $0.canBecomeMain && $0.contentView != nil }
            }
            await waitUntil { settingsWindow() != nil }
            guard let settings = settingsWindow(), let panel = settings.contentView else { exit(15) }
            theme.tint = .violet
            await capture(panel, home, "appearance")
            theme.appearance = .dark
            theme.density = .compact
            theme.reduceMotion = true
            theme.tint = .jade
            await waitUntil {
                [settings, window].allSatisfy { $0.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
            }
            await capture(panel, home, "appearance-dark")
            settings.performClose(nil)
            window.makeKeyAndOrderFront(nil)
            guard model.uploads == selected, model.preferences[key] == beforeTheme,
                  model.downloads.isEmpty, model.filterKey == key else { exit(16) }
            await capture(view, home, "theme-scanning")
            model.undoSelection()
            guard model.uploads == ["claude"] else { exit(17) }
            model.redoSelection()
            guard model.uploads == selected else { exit(18) }
            theme.reset()
            theme.appearance = .light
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

            await exerciseEditing(model, view: view, home: home)
            model.openRange(.download, tab: "Skills")
            await capture(view, home, "skills")
            window.setContentSize(NSSize(width: 870, height: 600))
            theme.appearance = .dark
            theme.tint = .jade
            theme.density = .compact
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
            model.section = "概览"
            await capture(view, home, "overview-dark")
            theme.reset()
            theme.appearance = .light
            window.setContentSize(NSSize(width: 1080, height: 740))

            model.section = "设备与设置"
            await capture(view, home, "setup")
            model.github = GitHubList(github: GitHubUser(login: "example", id: 1), source: "app",
                                      repositories: [])
            await capture(view, home, "new-repository")
            model.github = GitHubList(github: GitHubUser(login: "example", id: 1), source: "app",
                                      repositories: ["example/drafts", "example/PeaceRelay-vault"])
            await capture(view, home, "repository")
            model.setup.isJoining = true
            model.section = "概览"
            try? await Task.sleep(for: .milliseconds(100))
            model.section = "设备与设置"
            window.setContentSize(NSSize(width: 870, height: 600))
            await capture(view, home, "joining")
            guard model.setup.chosen == "example/PeaceRelay-vault", model.setup.isJoining else { exit(19) }
            window.setContentSize(NSSize(width: 1080, height: 740))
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
            // Open the review from the current scope, just like the toolbar.
            // Keep the minimum-width window and its filter alive under the sheet.
            let reviewKey = model.filterKey
            let reviewFilter = model.preferences[reviewKey]
            let reviewSelection = model.downloads
            model.reviewDirection = .download
            model.review = demo.plan
            await waitUntil { window.sheets.first?.isVisible == true }
            guard let sheet = window.sheets.first?.contentView else { exit(6) }
            await capture(sheet, home, "download")
            model.inspect(["claude"])
            guard model.localFiles == nil, !model.canEditScope else { exit(27) }
            model.adjustReviewScope()
            await waitUntil { window.sheets.isEmpty }
            guard model.section == "同步范围", model.filterKey == reviewKey,
                  model.preferences[reviewKey] == reviewFilter,
                  model.downloads == reviewSelection, model.canEditScope else { exit(28) }
            await capture(view, home, "dismissed")
            theme.reset()
            window.setFrame(originalFrame, display: false)
            NSApp.terminate(nil)
        }
    }

    private static func isDisposableHome(_ path: String) -> Bool {
        let home = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        return home.lastPathComponent.hasPrefix("peacerelay-ui.") &&
            home.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path
    }

    private static func exerciseEditing(_ model: Model, view: NSView, home: String) async {
        model.openRange(.upload, tab: "Skills")
        model.choose(["skill:demo"], add: true)
        model.saveScope()
        guard model.savingScope, model.canEditScope else { exit(20) }
        model.choose(["skill:demo-format"], add: true)
        await waitUntil { !model.busy }
        guard model.error.isEmpty, model.catalog.savedUploads == ["skill:demo"],
              model.uploads == ["skill:demo", "skill:demo-format"], model.dirty else { exit(21) }
        model.restoreSelections()
        model.choose(["skill:demo"], add: false)
        model.saveScope()
        await waitUntil { !model.busy }
        guard model.error.isEmpty, !model.dirty, model.uploads.isEmpty else { exit(22) }
        model.restoreSelections()

        let saved = model.snapshot
        var large = saved
        large.catalog += (1...2000).map { number in
            let name = "example-" + String(number)
            return Item(id: "skill:" + name, title: name, count: 1)
        }
        model.snapshot = large
        await waitUntil { searchField(in: view) != nil }
        guard let field = searchField(in: view) else { exit(23) }
        // Exercise the actual search-field coordinator and its binding in the
        // signed app, including clear after an empty result.
        for term in ["ex", "example-1", "not-in-the-catalog", "", "example-17"] {
            field.stringValue = term
            field.sendAction(field.action, to: field.target)
            guard model.preferences[model.filterKey].search == term else { exit(24) }
        }
        let result = ScopeResults(model, filter: model.preferences[model.filterKey])
        guard result.ids.count == 111 else { exit(25) }
        model.choose(result.ids, add: true)
        model.undoSelection()
        model.redoSelection()
        guard model.uploads.count == 111, model.downloads.isEmpty else { exit(26) }
        await capture(view, home, "long-list")
        model.restoreSelections()
        model.snapshot = saved
        model.preferences[model.filterKey].clear()
    }

    private static func searchField(in view: NSView) -> NSSearchField? {
        if let field = view as? NSSearchField, !field.isHiddenOrHasHiddenAncestor,
           field.placeholderString?.contains("Skill") == true { return field }
        for child in view.subviews {
            if let field = searchField(in: child) { return field }
        }
        return nil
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

    static func notice(_ message: String) {
        // Log only fixed stage names, never fixture contents, user paths or errors.
        FileHandle.standardError.write(Data("[PeaceRelay UI] \(message)\n".utf8))
    }

    private static func waitUntil(timeout: Int = 14, line: Int = #line, _ condition: () -> Bool) async {
        for _ in 0..<(timeout * 10) {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        notice("Timed out at PreviewChecks.swift line \(line)")
        exit(7)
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
            // Publish the finished image in one rename. The test driver may
            // read it on another thread while a slow runner is encoding it.
            let pending = url.appendingPathExtension("pending")
            try png.write(to: pending, options: .withoutOverwriting)
            try FileManager.default.moveItem(at: pending, to: url)
            notice("Captured \(name)")
        } catch { exit(4) }
    }
}
