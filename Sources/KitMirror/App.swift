import SwiftUI
import AppKit

let accent = Color(red: 0.14, green: 0.38, blue: 0.84)
let mintInk = Color(red: 0.10, green: 0.58, blue: 0.45)

@main struct KitMirrorApp: App {
    @StateObject private var model = Model()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("KitMirror", id: "main") {
            Dashboard().environmentObject(model)
                .frame(minWidth: 900, minHeight: 625)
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
                            NSApp.terminate(nil)
                        }
                    }
                }
        }
        .defaultSize(width: 1000, height: 710)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("同步") {
                Button("立即拉取") { model.run(["pull"], success: "已完成拉取") }
                    .keyboardShortcut("r").disabled(!model.snapshot.configured || model.busy || model.dirty)
                Button("预览推送") { model.run(["preview"]) }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!model.snapshot.configured || model.busy || model.dirty)
            }
        }
        MenuBarExtra("KitMirror", systemImage: model.snapshot.conflicts.isEmpty
                     ? "arrow.triangle.2.circlepath" : "exclamationmark.arrow.triangle.2.circlepath") {
            Text(model.snapshot.configured ? model.snapshot.remote : "尚未连接私有仓库")
            Button("显示 KitMirror") { show("概览") }
            Button("消息中心 · \(model.snapshot.conflicts.count) 项待处理") { show("消息中心") }
            Button("立即拉取") { model.run(["pull"], success: "已完成拉取") }
                .disabled(!model.snapshot.configured || model.busy || model.dirty)
            Divider()
            Button("退出 KitMirror") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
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
                        ("设备与设置","slider.horizontal.3")]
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
                    if model.snapshot.configured {
                        Button("比较") { model.run(["plan"], success: "已比较，请查看消息中心") }
                        Button("立即拉取") { model.run(["pull"], success: "已完成拉取") }
                        Button("预览推送") { model.run(["preview"]) }.buttonStyle(.borderedProminent)
                    }
                }.controlSize(.large).disabled(model.busy || model.dirty)
                if model.dirty && model.section != "同步范围" {
                    Button("同步范围尚未保存，返回检查") { model.section = "同步范围" }.buttonStyle(.link)
                }
                if !model.error.isEmpty {
                    Label(model.error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !model.banner.isEmpty {
                    Label(model.banner, systemImage: "checkmark.circle.fill").foregroundStyle(mintInk)
                }
                Group {
                    switch model.section {
                    case "同步范围": ScopeView()
                    case "设备与设置": ScrollView { SettingsView() }
                    case "软件清单": Software()
                    case "消息中心": Inbox()
                    case "活动记录": ActivityView()
                    default: ScrollView { Overview() }
                    }
                }.disabled(model.busy).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.padding(30).background(Color(nsColor: .windowBackgroundColor))
        }.sheet(item: $model.review) { review in ReviewSheet(review: review).environmentObject(model) }
    }
}

struct Overview: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        let s = model.snapshot
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 11) {
                    Label(s.configured ? "私有仓库" : "初次使用", systemImage: "lock.fill")
                        .font(.subheadline.bold()).opacity(0.84)
                    Text(s.configured ? s.remote : "把熟悉的工作环境带到新 Mac")
                        .font(.title.bold()).textSelection(.enabled)
                    Text(s.configured ? (s.last.isEmpty ? "等待首次同步" : "最近版本  " + String(s.last.prefix(10))) :
                         "按需选择配置，确认后才会上传加密快照。")
                        .opacity(0.9)
                    Button(s.configured ? "管理同步范围" : "连接私有仓库") {
                        model.section = s.configured ? "同步范围" : "设备与设置"
                    }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(accent)
                        .controlSize(.large).padding(.top, 7)
                }
                Spacer()
                Image(systemName: "laptopcomputer.and.arrow.down")
                    .font(.system(size: 70, weight: .light)).opacity(0.72).accessibilityHidden(true)
            }.padding(26).foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(red: 0.13, green: 0.23, blue: 0.53), accent],
                           startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
            HStack(spacing: 12) {
                metric("已选范围", s.selected.count, "checklist", accent, "同步范围")
                metric("待处理冲突", s.conflicts.count, "tray", .orange, "消息中心")
                metric("已配对设备", s.members.count, "laptopcomputer", mintInk, "设备与设置")
            }
            Panel {
                Text(s.configured ? "同步状态" : "在两台 Mac 上开始").font(.headline)
                if s.configured {
                    Label("本机有 \(s.outgoing.count) 个文件待推送", systemImage: "arrow.up.circle")
                    Label(s.interval == 0 ? "手动拉取" : "每 \(s.interval) 分钟自动拉取",
                          systemImage: "arrow.triangle.2.circlepath")
                    if let event = s.events.first {
                        Text("上次操作  " + Date(timeIntervalSince1970: Double(event.time)).formatted())
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Label("第一台 Mac 连接空的私有仓库，选择配置并预览。", systemImage: "1.circle")
                    Label("第二台 Mac 生成配对码，由第一台确认。", systemImage: "2.circle")
                    Label("两台设备各自选择范围，定时或手动拉取。", systemImage: "3.circle")
                    Button("查看本机发现的 \(s.catalog.filter { $0.kind == "Skills" }.count) 个 Skill") {
                        model.section = "同步范围"
                    }.buttonStyle(.link)
                }
            }
        }
    }

    func metric(_ title: String, _ number: Int, _ icon: String, _ color: Color, _ target: String) -> some View {
        Button { model.section = target } label: {
            Panel {
                HStack { Label(title, systemImage: icon).foregroundStyle(color); Spacer() }
                Text("\(number)").font(.title.bold().monospacedDigit())
            }
        }.buttonStyle(.plain)
    }
}
