import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @State private var member = ""
    @State private var pendingCommand: [String] = []
    @State private var ask = false
    @State private var question = ""

    private func confirm(_ text: String, _ args: [String]) {
        pendingCommand = args
        question = text
        ask = true
    }

    var body: some View {
        let s = model.snapshot
        VStack(alignment: .leading, spacing: 16) {
            if !s.configured {
                GitHubSetup()
            } else {
                Panel {
                    Label(s.remote, systemImage: "lock.shield").font(.headline)
                    Text("GitHub 账号   " + (s.github_login.isEmpty ? "本机 GitHub CLI" : "@" + s.github_login))
                    Text("本机设备 ID   " + s.id).font(.body.monospaced()).textSelection(.enabled)
                    Toggle("核对 Claude Code 与 PeaceClaude 的账号", isOn: Binding(
                        get: { s.check_accounts },
                        set: { model.run(["account-check", $0 ? "on" : "off"]) }))
                    Text("开启后，上传预览将包含本仓库专用的账号核对摘要。不会复制登录会话。关闭后不再更新，历史快照仍保留旧摘要。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Panel {
                Label("设备配对", systemImage: "laptopcomputer").font(.headline)
                Text("配对码仅包含公钥。请通过可信渠道当面核对，勿在公开仓库粘贴。")
                    .foregroundStyle(.secondary)
                if !model.card.isEmpty {
                    Text("本机设备 ID   " + model.deviceID).font(.body.monospaced()).textSelection(.enabled)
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
                    Text("定时下载").font(.headline)
                    Picker("频率", selection: Binding(get: { s.interval }, set: { model.setInterval($0) })) {
                        Text("仅手动").tag(0)
                        ForEach([5,15,30,60,240], id: \.self) { Text("每 \($0) 分钟").tag($0) }
                    }.frame(maxWidth: 315)
                    Text("应用在菜单栏运行时只应用已保存的下载范围。冲突或远端删除会进入消息中心。只对可信设备开启，配置可能包含脚本。")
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
    private func advice(for row: Change) -> String {
        if row.can_upload != true {
            return "这项仅允许下载。接受云端会先备份再替换本机文件。要保留本机内容，请跳过此版本。"
        }
        if row.can_download != true {
            return "这项仅允许上传。保留本地后仍需预览并确认上传。需要云端内容时，请先在下载范围中选中它。"
        }
        return "可先在本机合并，重新比较后选择保留本地。接受云端会先备份本机文件。"
    }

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
                            Text(readablePath(row.path)).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            if row.state == "conflict" {
                                Text(advice(for: row))
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            if !row.path.hasPrefix("package:") {
                            HStack {
                                if row.state == "removed_cloud" && row.can_download == true {
                                    Button("确认单项删除", role: .destructive) {
                                        selection = row; action = "delete"; ask = true
                                    }
                                } else if row.state != "upload" && row.can_download == true {
                                    Button("接受云端") { selection = row; action = "cloud"; ask = true }
                                }
                                if row.can_upload == true { Button("保留本地") { model.run(["resolve", row.id, "local"]) } }
                                Button("跳过此版本") { model.run(["resolve", row.id, "skip"]) }
                                Button("停同步此组") { model.run(["resolve", row.id, "exclude"]) }
                            }.disabled(model.dirty)
                            }
                        }
                    }
                }
            }.alert(action == "delete" ? "确认备份并删除本机文件？" : "确认备份并接受云端版本？", isPresented: $ask) {
                Button("取消", role: .cancel) {}
                Button("确认", role: .destructive) {
                    if let row = selection { model.run(["resolve", row.id, action]) }
                }
            } message: {
                Text((selection?.path ?? "") + "\n" + (action == "delete"
                     ? "先创建加密备份，再删除这一个文件。"
                     : "先为已有内容创建加密备份，再把云端版本写入本机。"))
            }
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
