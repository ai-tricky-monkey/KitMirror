import SwiftUI

struct CloudBadge: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        if !model.snapshot.configured {
            Label("仅限本机", systemImage: "icloud.slash").foregroundStyle(.secondary).font(.callout)
        } else if let report = model.badgeReport {
            let title = report.direction.title + (report.complete ? "已核验" : "待核对")
            Button { model.section = "核验结果" } label: {
                Label(title, systemImage: report.complete ? "checkmark.icloud.fill" : "exclamationmark.icloud")
                    .font(.callout.weight(.medium)).foregroundStyle(report.complete ? mintInk : Color.orange)
            }.buttonStyle(.plain).help("上次核验的快照 " + report.revision)
        } else {
            let state = model.dirty ? "未保存" : "待核验"
            Label(state, systemImage: "icloud").font(.callout).foregroundStyle(.secondary)
                .accessibilityLabel(Text(verbatim: state)).id(state)
                .help(model.draftDescription ?? "当前范围尚未核验")
        }
    }
}

struct Overview: View {
    @EnvironmentObject private var model: Model
    private var s: Snapshot { model.snapshot }
    private var skillSummary: String {
        let local = model.catalog.byKind["Skills"]?.filter { $0.count > 0 }.count ?? 0
        guard s.configured, !s.last.isEmpty else { return "本机发现 \(local) 个 Skill" }
        let remote = model.catalog.known.filter { $0.hasPrefix("skill:") }.count
        return "本机 \(local) 个 Skill  ·  云端快照 \(remote) 个"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 76, height: 76).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.configured ? s.remote : "在多台 Mac 间共享配置")
                        .font(.title2.bold()).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    Text(s.configured
                         ? (s.owner ? "主设备 · 可批准其他 Mac 加入" : "已配对 · 可以从云端恢复配置")
                         : "先在本机查看软件、配置和 Skills。确认上传后，才会写入私有仓库。")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(s.configured ? "管理设备" : "登录 GitHub") {
                    model.section = "设备与设置"
                }.controlSize(.large).buttonStyle(.borderedProminent)
            }
            if !s.conflicts.isEmpty {
                Button {
                    model.section = "消息中心"
                } label: {
                    HStack {
                        Label("有 \(s.conflicts.count) 项冲突需要处理", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Label("消息中心", systemImage: "chevron.right").labelStyle(.titleOnly)
                        Image(systemName: "chevron.right").font(.caption)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("同步范围").font(.headline)
                    Spacer()
                    Text(skillSummary).font(.callout).foregroundStyle(.secondary)
                }
                Panel {
                    scopeRow(.upload, s.upload.count, "选择可从这台 Mac 上传的软件与配置。")
                    Divider().padding(.leading, 42)
                    scopeRow(.download, s.download.count, "只恢复这台 Mac 需要的项目。")
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(s.configured ? "传输与核验" : "连接另一台 Mac").font(.headline)
                Panel {
                    if s.configured {
                        ForEach(Direction.allCases) { flow in
                            if flow == .download { Divider() }
                            HStack {
                                Label(flow == .upload ? "检查文件和授权设备" : "核对版本和缺失的软件",
                                      systemImage: flow == .upload ? "lock.icloud" : "arrow.down.doc")
                                Spacer()
                                Button("预览" + flow.title) { model.prepare(flow) }
                                    .disabled(model.dirty || model.loggingIn || model.busy)
                            }
                        }
                        Divider()
                        HStack {
                            Label(s.interval == 0 ? "仅手动下载" : "菜单栏运行时每 \(s.interval) 分钟下载一次",
                                  systemImage: "clock").foregroundStyle(.secondary)
                            Spacer()
                            Button("查看核验结果") { model.section = "核验结果" }
                        }
                    } else {
                        instruction(1, "在这台 Mac 选择并保存范围，登录 GitHub，连接空私库。")
                        instruction(2, "预览上传，核对配置和设备后确认加密上传。")
                        instruction(3, "在另一台 Mac 选择同一私库，完成配对，再预览下载。")
                    }
                }
                if !s.configured {
                    Label("两台 Mac 可以选择不同范围。账号与 Shell 文件默认关闭。", systemImage: "lock")
                        .foregroundStyle(.secondary).font(.callout)
                }
            }
        }.frame(maxWidth: 850)
    }

    private func instruction(_ step: Int, _ description: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "\(step).circle").font(.title3).foregroundStyle(.secondary)
            Text(description).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func scopeRow(_ flow: Direction, _ count: Int, _ hint: String) -> some View {
        Button { model.openRange(flow) } label: {
            HStack(spacing: 12) {
                Image(systemName: flow.symbol).font(.system(size: 23, weight: .medium))
                    .foregroundStyle(flow == .upload ? Color.accentColor : mintInk).frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(flow.scopeLabel).fontWeight(.medium)
                    Text(hint).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(count == 0 ? (flow == .upload && !s.configured ? "先预览本机" : "选择范围") : "已保存 \(count) 项")
                    .foregroundStyle(Color.accentColor).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.contentShape(Rectangle()).padding(.vertical, 2)
        }.buttonStyle(.plain)
    }
}
