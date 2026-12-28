import AppKit
import SwiftUI

private func statusInk(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
    })
}

let mintInk = statusInk(light: (0.04, 0.46, 0.29), dark: (0.34, 0.85, 0.64))
let warningInk = statusInk(light: (0.63, 0.31, 0.04), dark: (1, 0.72, 0.37))

@MainActor final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var model: Model?

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard PreviewChecks.enabled else { return }
        PreviewChecks.notice("AppKit launching")
        // The test window is a second instance. It doesn't need to take
        // ownership of the Dock tile or activate over the user's application.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard PreviewChecks.enabled else { return }
        PreviewChecks.notice("AppKit ready")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.model == nil {
                let visible = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }.count
                PreviewChecks.notice("Waiting for main view. Visible windows \(visible)")
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.dirty || model.stage != nil || model.savingScope else { return .terminateNow }
        if model.savingScope {
            let message = NSAlert()
            message.messageText = "正在保存同步范围"
            message.informativeText = "请在保存完成后再退出 PeaceRelay。"
            message.addButton(withTitle: "好")
            message.runModal()
            return .terminateCancel
        }
        let alert = NSAlert()
        alert.messageText = model.dirty ? "同步范围尚未保存" : "正在同步"
        alert.informativeText = model.dirty ? "退出将丢失刚才的选择。可以返回同步范围，按 ⌘S 保存到这台 Mac。" : "请在传输和核验结束后再退出 PeaceRelay。"
        alert.addButton(withTitle: model.dirty ? "继续编辑" : "知道了")
        if model.dirty { alert.addButton(withTitle: "放弃更改并退出").hasDestructiveAction = true }
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main @MainActor struct PeaceRelayApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var delegate
    @State private var model = Model()
    @State private var appearance = AppearancePreferences(
        defaults: PreviewChecks.enabled ? nil : .standard
    )
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    init() {
        if PreviewChecks.enabled { PreviewChecks.notice("SwiftUI app initialized") }
    }

    private var canPreview: Bool {
        model.snapshot.configured && !model.busy && !model.loggingIn && !model.dirty &&
            model.localFiles == nil && model.review == nil
    }

    var body: some Scene {
        Window("PeaceRelay", id: "main") {
            Dashboard()
                .environment(model)
                .modifier(RelayTheme(preferences: appearance))
                .frame(minWidth: 870, minHeight: 600)
                .onAppear {
                    delegate.model = model
                    if PreviewChecks.enabled {
                        PreviewChecks.run(model, theme: appearance, openSettings: openSettings)
                    } else {
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
        }
        .defaultSize(width: 1080, height: 740)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            CommandMenu("同步") {
                Button("搜索当前列表") {
                    if model.localFiles != nil { model.previewFindRequest += 1 }
                    else { model.findRequest += 1 }
                }
                    .keyboardShortcut("f")
                    .disabled((!["同步范围","软件管理"].contains(model.section) && model.localFiles == nil) || model.review != nil || model.localFiles?.path != nil)
                Button("保存范围") { model.saveScope() }
                    .keyboardShortcut("s")
                    .disabled(!model.dirty || !model.canEditScope || model.busy)
                Divider()
                Button(Direction.upload.scopeLabel) { model.openRange(.upload, tab: model.scopeTab) }
                    .keyboardShortcut("1").disabled(model.localFiles != nil || model.review != nil)
                Button(Direction.download.scopeLabel) { model.openRange(.download, tab: model.scopeTab) }
                    .keyboardShortcut("2").disabled(model.localFiles != nil || model.review != nil)
                Divider()
                Button("预览下载") { model.prepare(.download) }
                    .keyboardShortcut("r").disabled(!canPreview)
                Button("预览上传") { model.prepare(.upload) }
                    .keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!canPreview)
            }
        }
        Settings {
            AppearanceView().modifier(RelayTheme(preferences: appearance))
        }
        .windowResizability(.contentSize)
        MenuBarExtra("PeaceRelay", systemImage: model.snapshot.conflicts.isEmpty
                     ? "arrow.triangle.2.circlepath" : "exclamationmark.arrow.triangle.2.circlepath") {
            Text(model.snapshot.configured ? model.snapshot.remote : "尚未连接私有仓库")
            Button("显示 PeaceRelay") { show("概览") }
            Button("消息中心 · \(model.snapshot.conflicts.count) 项待处理") { show("消息中心") }
            Button("预览下载") {
                show("同步范围")
                model.prepare(.download)
            }.disabled(!canPreview)
            Divider()
            SettingsLink { Text("外观设置…") }
            Button("退出 PeaceRelay") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }

    private func show(_ section: String) {
        model.section = section
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
