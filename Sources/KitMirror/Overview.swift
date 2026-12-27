import SwiftUI

struct CloudBadge: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        if !model.snapshot.configured {
            Label("仅限本机", systemImage: "icloud.slash").foregroundStyle(.secondary).font(.callout)
        } else if let report = model.report, !model.dirty {
            let title = report.direction.title + (report.complete ? "已核验" : "待核对")
            Button { model.section = "核验结果" } label: {
                Label(title, systemImage: report.complete ? "checkmark.icloud.fill" : "exclamationmark.icloud")
                    .font(.callout.weight(.medium)).foregroundStyle(report.complete ? mintInk : Color.orange)
            }.buttonStyle(.plain).help("上次核验的快照 " + report.revision)
        } else {
            Label(model.dirty ? "未保存" : "待核验", systemImage: "icloud").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct Overview: View {
    @EnvironmentObject private var model: Model
    private var s: Snapshot { model.snapshot }
    private var skillCounts: String {
        let local = s.catalog.filter { $0.kind == "Skills" && $0.count > 0 }.count
        guard s.configured, !s.last.isEmpty else { return "本机发现 \(local) 个 Skill" }
        let remote = s.known.filter { $0.hasPrefix("skill:") }.count
        return "Skill  ·  本机 \(local) 个  ·  云端 \(remote) 个"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 10) {
                    Label(s.configured ? "GitHub 私有仓库" : "首次设置", systemImage: "lock.fill")
                        .font(.subheadline.bold()).opacity(0.86)
                    Text(s.configured ? s.remote : "让新 Mac 用上熟悉的配置")
                        .font(.title.bold()).lineLimit(2).textSelection(.enabled)
                    Text(s.configured ? (s.owner ? "主设备 · 在这里批准新 Mac 的配对请求" : "已配对 · 从云端选择需要的配置")
                         : "先在本机预览。登录 GitHub 后，按需上传或下载。")
                        .opacity(0.92).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(s.configured ? "选择同步范围" : "登录 GitHub") {
                            if s.configured { model.openRange(s.owner ? .upload : .download) }
                            else { model.section = "设备与设置" }
                        }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(accent)
                        if !s.configured {
                            Button("先预览本机") { model.openRange(.upload) }
                                .buttonStyle(.plain).foregroundStyle(.white).padding(.leading, 10)
                        }
                    }.controlSize(.large).padding(.top, 4)
                }
                Spacer()
                Image(systemName: "laptopcomputer.and.arrow.down").font(.system(size: 62, weight: .light))
                    .opacity(0.76).accessibilityHidden(true)
            }.padding(24).foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(red: 0.13, green: 0.23, blue: 0.53), accent],
                                           startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 12) {
                metric("上传范围", s.upload.count, "arrow.up.circle", accent) { model.openRange(.upload) }
                metric("下载范围", s.download.count, "arrow.down.circle", mintInk) { model.openRange(.download) }
                metric("待处理冲突", s.conflicts.count, "tray", .orange) { model.section = "消息中心" }
            }
            Panel {
                HStack {
                    Text("设置与同步").font(.headline)
                    Spacer()
                    Text(skillCounts).foregroundStyle(.secondary).monospacedDigit()
                }
                step(1, s.configured ? "已连接 " + s.remote : "登录 GitHub，创建或选择私有仓库",
                     s.configured ? "管理设备" : "开始连接", s.configured) { model.section = "设备与设置" }
                Divider()
                step(2, "选择软件、配置和 Skills，分别保存上传与下载范围",
                     "选择范围", !s.selected.isEmpty && !model.dirty) { model.openRange(s.configured && !s.owner ? .download : .upload) }
                Divider()
                step(3, s.configured && !s.owner ? "预览下载，检查版本和缺失的软件" : "预览上传，核对文件、软件版本和授权设备",
                     s.configured && !s.owner ? "预览下载" : "预览上传",
                     s.events.contains { $0.action == (s.owner ? "push" : "pull") }) {
                    let direction: Direction = s.configured && !s.owner ? .download : .upload
                    if s.selected.isEmpty || model.dirty { model.openRange(direction) }
                    else { model.prepare(direction) }
                }
                Divider()
                step(4, "核验配置内容、软件版本和登录状态", "查看结果",
                     model.report?.complete == true && !model.dirty) { model.section = "核验结果" }
            }
            if !s.configured {
                Text("第二台 Mac 选择已有仓库并完成设备配对。每台设备保存自己的范围，账号与 Shell 默认关闭。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Label(s.interval == 0 ? "仅手动下载" : "菜单栏运行时每 \(s.interval) 分钟下载一次",
                      systemImage: "clock").foregroundStyle(.secondary)
            }
        }
    }

    private func step(_ number: Int, _ text: String, _ title: String, _ done: Bool, _ action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title3).foregroundStyle(done ? mintInk : accent)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(title, action: action).buttonStyle(.link)
        }
    }

    private func metric(_ title: String, _ count: Int, _ icon: String, _ color: Color,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Panel {
                HStack { Label(title, systemImage: icon).foregroundStyle(color); Spacer() }
                Text("\(count)").font(.title2.bold().monospacedDigit())
            }
        }.buttonStyle(.plain)
    }
}
