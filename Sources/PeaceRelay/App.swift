import AppKit
import SwiftUI

let accent = Color.accentColor
let mintInk = Color(nsColor: .systemGreen)

@MainActor final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var model: Model?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.dirty || model.stage != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = model.dirty ? "同步范围尚未保存" : "正在同步"
        alert.informativeText = model.dirty ? "退出将丢失刚才的选择。可以返回同步范围，按 ⌘S 保存到这台 Mac。" : "请在传输和核验结束后再退出 PeaceRelay。"
        alert.addButton(withTitle: model.dirty ? "继续编辑" : "知道了")
        if model.dirty { alert.addButton(withTitle: "放弃更改并退出").hasDestructiveAction = true }
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main struct PeaceRelayApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var delegate
    @StateObject private var model = Model()
    @Environment(\.openWindow) private var openWindow

    private var canPreview: Bool {
        model.snapshot.configured && !model.busy && !model.loggingIn && !model.dirty &&
            model.localFiles == nil && model.review == nil
    }

    var body: some Scene {
        Window("PeaceRelay", id: "main") {
            Dashboard()
                .environmentObject(model)
                .frame(minWidth: 870, minHeight: 600)
                .onAppear {
                    delegate.model = model
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    if CommandLine.arguments.contains("--peacerelay-smoke") {
                        PreviewChecks.run(model)
                    }
                }
        }
        .defaultSize(width: 1080, height: 740)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            CommandMenu("同步") {
                Button("搜索当前列表") { model.findRequest += 1 }
                    .keyboardShortcut("f")
                    .disabled(!["同步范围","软件管理"].contains(model.section) || model.localFiles != nil || model.review != nil)
                Button("保存范围") { model.saveScope() }
                    .keyboardShortcut("s")
                    .disabled(!model.dirty || !model.canEditScope)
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
            Button("退出 PeaceRelay") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }

    private func show(_ section: String) {
        model.section = section
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
