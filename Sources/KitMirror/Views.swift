import SwiftUI
import AppKit

struct ScopeView: View {
    @EnvironmentObject private var model: Model
    @State private var kind = "应用"
    @State private var search = ""
    private let descriptions = [
        "codex": "配置、插件声明和全局指令",
        "claude": "CLI、桌面端、插件声明和全局指令",
        "gemini": "应用设置和全局指令",
        "agents": "共享 MCP 服务声明和全局记忆规则",
        "shell": "启动脚本、环境变量，可能包含可执行内容",
        "accounts": "整份账号配置，可能包含多个服务的凭据",
        "tools": "Homebrew 软件与插件清单，不自动执行安装"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Picker("分类", selection: $kind) {
                ForEach(["应用", "Skills", "Profiles"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).labelsHidden()
            TextField("搜索配置", text: $search).textFieldStyle(.roundedBorder)
            Text("只同步勾选项。取消勾选会停止同步，保留两端已有文件。")
                .foregroundStyle(.secondary)
            let items = model.snapshot.catalog.filter {
                $0.kind == kind && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search))
            }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            if items.isEmpty {
                ContentUnavailableView("暂无匹配项", systemImage: "square.stack", description:
                    Text(kind == "Profiles" ? "在 ~/.config/kitmirror/profiles/ 下按名称放置配置，或先比较云端。" : "尝试其他关键词。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 14) {
                                Image(systemName: item.icon).foregroundStyle(item.id == "accounts" ? .orange : accent)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).fontWeight(.medium).lineLimit(2)
                                    Text(descriptions[item.id] ?? (item.count == 0 ? "可从云端恢复" : "本机有 \(item.count) 个引用或来源"))
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("同步 " + item.title, isOn: Binding(get: {
                                    model.selection.contains(item.id)
                                }, set: { active in
                                    if active { model.selection.insert(item.id) }
                                    else { model.selection.remove(item.id) }
                                })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }.padding(.vertical, 13).padding(.horizontal, 16)
                            Divider()
                        }
                    }
                }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            }
            HStack {
                Text("已选 \(model.selection.count) 项").foregroundStyle(.secondary)
                Spacer()
                Button("预览本机文件") { model.run(["inspect"] + model.selection.sorted()) }
                    .disabled(model.selection.isEmpty)
                if model.snapshot.configured {
                    Button("取消更改") { model.selection = Set(model.snapshot.selected) }.disabled(!model.dirty)
                    Button("保存范围") {
                        model.run(["select"] + model.selection.sorted(), success: "范围已保存，尚未推送")
                    }.buttonStyle(.borderedProminent).disabled(!model.dirty)
                } else {
                    Button("先连接仓库") { model.section = "设备与设置" }
                }
            }.controlSize(.large)
        }.sheet(item: $model.localFiles) { files in
            VStack(alignment: .leading, spacing: 14) {
                Text("本机预览 · " + String(files.paths.count) + " 个文件或链接").font(.title2.bold())
                Text("仅查看相对路径，未读取文件内容或访问网络。软件名称可在「软件清单」中预览。")
                    .foregroundStyle(.secondary)
                List(files.paths, id: \.self) { name in
                    Text(name).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
                Button("完成") { model.localFiles = nil }.keyboardShortcut(.defaultAction)
            }.padding(22).frame(width: 640, height: 470)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @State private var repo = ""
    @State private var owner = ""
    @State private var member = ""
    @State private var pendingCommand: [String] = []
    @State private var ask = false
    @State private var question = ""
    @State private var join = false

    private func confirm(_ text: String, _ args: [String]) {
        pendingCommand = args
        question = text
        ask = true
    }

    var body: some View {
        let s = model.snapshot
        VStack(alignment: .leading, spacing: 16) {
            if !s.configured {
                Panel {
                    Label("连接 GitHub 私有仓库", systemImage: "lock.shield.fill").font(.headline)
                    Text("请先在本机登录 GitHub CLI，并安装 age。首台设备需要一个空的私有仓库。")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Picker("连接方式", selection: $join) {
                        Text("第一台 Mac").tag(false)
                        Text("加入已有设备").tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                    TextField("所有者/仓库名", text: $repo).textFieldStyle(.roundedBorder)
                    if join {
                        TextField("第一台 Mac 的公开配对码", text: $owner).textFieldStyle(.roundedBorder)
                        Text("先将下方的本机配对码交给主设备批准。接入后点「比较」发现云端范围。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button("连接并检查隐私设置") {
                        model.run(["init", repo.trimmingCharacters(in: .whitespacesAndNewlines)] +
                                  (join ? ["--owner", owner.trimmingCharacters(in: .whitespacesAndNewlines)] : []))
                    }.buttonStyle(.borderedProminent).disabled(repo.isEmpty || (join && owner.isEmpty))
                }
            }
            Panel {
                Label("设备配对", systemImage: "laptopcomputer").font(.headline)
                Text("配对码仅包含公钥。请通过可信渠道当面核对，勿在公开仓库粘贴。")
                    .foregroundStyle(.secondary)
                if !model.card.isEmpty {
                    Text(model.card).lineLimit(2).textSelection(.enabled).font(.system(.caption, design: .monospaced))
                    Button("复制本机配对码") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.card, forType: .string)
                        model.banner = "已复制公开配对码"
                    }
                } else {
                    Button("获取本机配对码") { model.run(["identity"]) }
                }
                if s.configured {
                    ForEach(s.members, id: \.self) { device in
                        HStack {
                            Text(device).font(.system(.body, design: .monospaced))
                            if device == s.id { Text("本机").foregroundStyle(mintInk) }
                            Spacer()
                            if s.owner && device != s.id {
                                Button("移除", role: .destructive) {
                                    confirm("后续快照将排除此设备。已有副本仍可读取，必要时请轮换凭据。", ["revoke", device])
                                }
                            }
                        }
                    }
                    if s.owner {
                        HStack {
                            TextField("新设备的公开配对码", text: $member).textFieldStyle(.roundedBorder)
                            Button("批准设备") {
                                confirm("此设备将能解密全部已发布内容，包括已选账号。确认已核对配对码？",
                                        ["pair", member.trimmingCharacters(in: .whitespacesAndNewlines)])
                            }.disabled(member.isEmpty || s.last.isEmpty)
                        }
                    }
                }
            }
            if s.configured {
                Panel {
                    Text("自动拉取").font(.headline)
                    Picker("频率", selection: Binding(get: { s.interval }, set: { model.setInterval($0) })) {
                        Text("仅手动").tag(0)
                        ForEach([5,15,30,60,240], id: \.self) { Text("每 \($0) 分钟").tag($0) }
                    }.frame(maxWidth: 315)
                    Text("应用在菜单栏运行时定时拉取。冲突或远端删除会进入消息中心。只对可信设备开启，配置可能包含脚本。")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Toggle("首次推送后，将脱敏事件加密写入独立分支", isOn:
                        Binding(get: { s.share_events }, set: { model.run(["events", $0 ? "on" : "off"]) }))
                    Divider()
                    HStack {
                        Button("生成软件清单") {
                            confirm("读取本机 Homebrew 和插件名称，更新本地清单。此操作不会上传。", ["inventory"])
                        }
                        Button("恢复上次备份") {
                            confirm("只恢复上次操作后未再编辑的已有文件。", ["restore","--confirm","last"])
                        }
                    }
                }
            }
        }.alert("确认操作", isPresented: $ask) {
            Button("取消", role: .cancel) {}
            Button("确认") {
                model.run(pendingCommand, success: "操作已完成")
                member = ""
            }
        } message: { Text(question) }
    }
}

struct Inbox: View {
    @EnvironmentObject private var model: Model
    @State private var selection: Change?
    @State private var action = ""
    @State private var ask = false
    var body: some View {
        let rows = model.snapshot.pending
        if rows.isEmpty {
            ContentUnavailableView("暂无待办", systemImage: "checkmark.circle",
                                   description: Text("点击「比较」检查已选范围内的本机和云端差异。"))
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(rows) { row in
                        Panel {
                            Label(row.title, systemImage: row.needsChoice ? "exclamationmark.circle" : "doc.text")
                                .foregroundStyle(row.needsChoice ? .orange : accent)
                            Text(row.path).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            if row.state == "conflict" {
                                Text("建议先在本机编辑和合并，再重新比较并选择保留本地。此处不展示凭据内容。")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            HStack {
                                if row.state == "removed_cloud" {
                                    Button("确认单项删除", role: .destructive) {
                                        selection = row; action = "delete"; ask = true
                                    }
                                } else if row.state != "upload" {
                                    Button("接受云端") { selection = row; action = "cloud"; ask = true }
                                }
                                Button("保留本地") { model.run(["resolve", row.id, "local"]) }
                                Button("跳过此版本") { model.run(["resolve", row.id, "skip"]) }
                                Button("停同步此组") { model.run(["resolve", row.id, "exclude"]) }
                            }.disabled(model.dirty)
                        }
                    }
                }
            }.alert("确认更改本机文件", isPresented: $ask) {
                Button("取消", role: .cancel) {}
                Button("确认", role: .destructive) {
                    if let row = selection { model.run(["resolve", row.id, action]) }
                }
            } message: { Text(selection?.path ?? "") }
        }
    }
}

struct ActivityView: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        let events = model.snapshot.events
        if events.isEmpty {
            ContentUnavailableView("暂无活动", systemImage: "clock", description: Text("本机最近 100 次同步和冲突处理会显示在这里。"))
        } else {
            ScrollView {
                Panel {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                        HStack {
                            Image(systemName: event.event_failed == true ? "exclamationmark.circle" : "checkmark.circle.fill")
                                .foregroundStyle(event.event_failed == true ? .orange : mintInk)
                            Text(["pull":"拉取", "push":"推送", "pair":"配对", "revoke":"移除设备"][event.action] ?? "处理待办")
                            Text("\(event.count) 项").foregroundStyle(.secondary)
                            if event.event_failed == true { Text("事件未上传").foregroundStyle(.orange) }
                            Spacer()
                            Text(Date(timeIntervalSince1970: Double(event.time)).formatted()).font(.callout)
                        }
                        Divider()
                    }
                }
            }
        }
    }
}

struct ReviewSheet: View {
    @EnvironmentObject private var model: Model
    let review: Review
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("确认推送范围").font(.title.bold())
            Text("\(review.remote)  ·  \(review.rows.count) 个变更  ·  \(review.devices.count) 台授权设备")
                .foregroundStyle(.secondary)
            if review.groups.contains("accounts") {
                Label("包含完整账号配置。所有已配对设备均可解密。", systemImage: "key.fill").foregroundStyle(.orange)
            }
            List(review.rows) { row in
                HStack {
                    Text(row.title).foregroundStyle(row.state == "removed_local" ? .orange : accent)
                    Text(row.path).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
            }.frame(minHeight: 270)
            Text("仅传输加密快照。预览后如果文件、设备或云端发生变化，本次推送会被拒绝。")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { model.review = nil }.keyboardShortcut(.cancelAction)
                Button("确认加密并推送") {
                    model.review = nil
                    model.run(["push", "--confirm", review.review], success: "已推送加密快照")
                }.buttonStyle(.borderedProminent)
            }
        }.padding(25).frame(width: 645, height: 510)
    }
}
