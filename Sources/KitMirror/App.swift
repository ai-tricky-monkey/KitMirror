import SwiftUI
import AppKit

let accent = Color(red: 0.14, green: 0.38, blue: 0.84)
let mintInk = Color(red: 0.10, green: 0.58, blue: 0.45)

private struct SmokeTransfer: Decodable {
    let original, state: Snapshot
    let plan: Review
    let uploaded, result: Verification
}

@main struct KitMirrorApp: App {
    @StateObject private var model = Model()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("KitMirror", id: "main") {
            Dashboard().environmentObject(model)
                .frame(minWidth: 970, minHeight: 670)
                .tint(accent)
                .onAppear { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
                    if CommandLine.arguments.contains("--kitmirror-smoke") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            guard model.loaded, !model.snapshot.configured,
                                  model.snapshot.catalog.contains(where: { $0.id == "skill:demo" }),
                                  let view = NSApp.windows.first(where: { $0.title == "KitMirror" })?.contentView,
                                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds),
                                  let home = ProcessInfo.processInfo.environment["HOME"] else { exit(3) }
                            view.cacheDisplay(in: view.bounds, to: rep)
                            let url = URL(fileURLWithPath: home).appendingPathComponent("KitMirror-preview.png")
                            try? rep.representation(using: .png, properties: [:])?.write(to: url, options: .withoutOverwriting)
                            model.openRange(.upload)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                saveView(view, at: home, name: "scope")
                                showSampleSoftware()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                    saveView(view, at: home, name: "software")
                                    model.restoreSelections()
                                    model.openRange(.download, tab: "Skills")
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                        saveView(view, at: home, name: "skills")
                                        model.section = "设备与设置"
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                            saveView(view, at: home, name: "setup")
                                            captureTransfer(view, at: home)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
        }
        .defaultSize(width: 1060, height: 745)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("同步") {
                Button("预览下载") { model.prepare(.download) }
                    .keyboardShortcut("r").disabled(!model.snapshot.configured || model.busy || model.loggingIn || model.dirty)
                Button("预览上传") { model.prepare(.upload) }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!model.snapshot.configured || model.busy || model.loggingIn || model.dirty)
            }
        }
        MenuBarExtra("KitMirror", systemImage: model.snapshot.conflicts.isEmpty
                     ? "arrow.triangle.2.circlepath" : "exclamationmark.arrow.triangle.2.circlepath") {
            Text(model.snapshot.configured ? model.snapshot.remote : "尚未连接私有仓库")
            Button("显示 KitMirror") { show("概览") }
            Button("消息中心 · \(model.snapshot.conflicts.count) 项待处理") { show("消息中心") }
            Button("预览下载") { model.prepare(.download) }
                .disabled(!model.snapshot.configured || model.busy || model.loggingIn || model.dirty)
            Divider()
            Button("退出 KitMirror") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }

    private func showSampleSoftware() {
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
        model.inventory = ["cask":["claude"], "formula":["sample"]]
        model.installedVersions = ["claude":"2.3.0", "claude-desktop":"1.0.1", "codex":"1.2.1",
                                   "gemini":"1.3.0", "peaceclaude":"0.4.0"]
    }

    private func captureTransfer(_ view: NSView, at home: String) {
        let file = URL(fileURLWithPath: home).appendingPathComponent("KitMirror-demo.json")
        guard let data = try? Data(contentsOf: file),
              let demo = try? JSONDecoder().decode(SmokeTransfer.self, from: data),
              demo.state.remote == "example/KitMirror-vault", demo.state.interval == 0,
              demo.original.remote == demo.state.remote, demo.original.interval == 0,
              demo.uploaded.complete, !demo.result.complete else { exit(5) }
        model.snapshot = demo.original
        model.restoreSelections()
        model.section = "核验结果"
        model.report = demo.uploaded
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            saveView(view, at: home, name: "upload")
            model.snapshot = demo.state
            model.restoreSelections()
            model.report = demo.result
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                saveView(view, at: home, name: "verification")
                model.reviewDirection = .download
                model.review = demo.plan
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    guard let sheet = view.window?.sheets.first?.contentView else { exit(6) }
                    saveView(sheet, at: home, name: "download")
                    // Close the modal window before asking AppKit to terminate.
                    model.review = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        guard view.window?.sheets.isEmpty == true else { exit(7) }
                        saveView(view, at: home, name: "dismissed")
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    private func saveView(_ view: NSView, at home: String, name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(4) }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = URL(fileURLWithPath: home).appendingPathComponent("KitMirror-" + name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url, options: .withoutOverwriting)
    }

    private func show(_ section: String) {
        model.section = section
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct Mark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [.indigo, accent],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "square.2.layers.3d.fill").font(.system(size: 23, weight: .semibold))
                .foregroundStyle(.white)
        }.frame(width: 42, height: 42)
    }
}

struct Panel<Contents: View>: View {
    @ViewBuilder var contents: Contents
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { contents }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.075)))
    }
}

struct Dashboard: View {
    @EnvironmentObject private var model: Model
    private let tabs = [("概览","square.grid.2x2"), ("同步范围","checklist"),
                        ("软件清单","shippingbox"), ("消息中心","tray"), ("活动记录","clock.arrow.circlepath"),
                        ("核验结果","checkmark.seal"), ("设备与设置","slider.horizontal.3")]
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 11) {
                    Mark()
                    VStack(alignment: .leading) {
                        Text("KitMirror").font(.title2.bold())
                        Text("个人配置同步").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.bottom, 26)
                ForEach(tabs, id: \.0) { title, icon in
                    let current = title == model.section
                    Button { model.section = title } label: {
                        HStack(spacing: 10) {
                            Image(systemName: icon).frame(width: 20)
                            Text(title).fontWeight(current ? .semibold : .regular)
                            Spacer()
                            if title == "消息中心" && !model.snapshot.conflicts.isEmpty {
                                Text("\(model.snapshot.conflicts.count)").foregroundStyle(.white)
                                    .padding(.horizontal, 6).background(.orange, in: Capsule())
                            }
                        }.padding(.horizontal, 12).frame(height: 39)
                            .foregroundStyle(current ? accent : Color.primary)
                            .background(current ? accent.opacity(0.12) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Divider()
                Label(model.snapshot.configured ? "已连接私有仓库" : "仅限本机", systemImage: "lock.shield")
                    .font(.callout.weight(.medium))
                Text(model.snapshot.configured ? model.snapshot.remote : "尚未上传任何内容")
                    .foregroundStyle(.secondary).font(.caption).lineLimit(2)
            }.padding(.horizontal, 17).padding(.top, 46).padding(.bottom, 24)
                .frame(width: 208).background(.bar)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(model.section).font(.system(size: 26, weight: .bold))
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                    CloudBadge()
                    if model.snapshot.configured {
                        Button("比较") { model.run(["plan"], success: "已比较，请查看消息中心") }
                        Button("预览下载") { model.prepare(.download) }
                        Button("预览上传") { model.prepare(.upload) }.buttonStyle(.borderedProminent)
                    }
                }.controlSize(.large).disabled(model.busy || model.loggingIn || model.dirty)
                if let stage = model.stage {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stage.title).font(.callout)
                        ProgressView(value: Double(stage.completed), total: Double(stage.total))
                            .accessibilityLabel(stage.title)
                    }
                }
                if model.dirty && model.section != "同步范围" {
                    Button("同步范围尚未保存，返回检查") { model.section = "同步范围" }.buttonStyle(.link)
                }
                if !model.error.isEmpty {
                    Label(model.error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !model.banner.isEmpty {
                    if model.report?.complete == false {
                        Label(model.banner, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                    } else {
                        Label(model.banner, systemImage: "checkmark.circle.fill").foregroundStyle(mintInk)
                    }
                }
                Group {
                    switch model.section {
                    case "同步范围": ScopeView()
                    case "设备与设置": ScrollView { SettingsView() }
                    case "软件清单": Software()
                    case "消息中心": Inbox()
                    case "活动记录": ActivityView()
                    case "核验结果": VerificationView()
                    default: ScrollView { Overview() }
                    }
                }.disabled(model.busy).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.padding(24).background(Color(nsColor: .windowBackgroundColor))
        }.sheet(item: $model.review) { review in ReviewSheet(review: review).environmentObject(model) }
    }
}
