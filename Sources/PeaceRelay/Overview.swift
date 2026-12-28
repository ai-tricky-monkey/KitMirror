import SwiftUI

struct CloudBadge: View {
    @Environment(Model.self) private var model
    var body: some View {
        if !model.snapshot.configured {
            Label("仅限本机", systemImage: "icloud.slash").foregroundStyle(.secondary).font(.callout)
        } else if let report = model.badgeReport {
            let title = report.direction.title + (report.complete ? "已核验" : "待核对")
            Button { model.section = "核验结果" } label: {
                Label(title, systemImage: report.complete ? "checkmark.icloud.fill" : "exclamationmark.icloud")
                    .font(.callout.weight(.medium)).foregroundStyle(report.complete ? mintInk : warningInk)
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
    @Environment(\.relay) private var style
    @Environment(Model.self) private var model
    private var state: Snapshot { model.snapshot }
    private var incomplete: Bool { model.badgeReport?.complete == false }
    private var needsChoice: Bool { !state.conflicts.isEmpty }
    private var title: String {
        if needsChoice { return "\(state.conflicts.count) 项差异需要处理" }
        if !state.configured { return "让新 Mac 用上熟悉的配置" }
        if model.dirty { return "有尚未保存的选择" }
        if incomplete { return "还有项目需要核对" }
        if let report = model.badgeReport { return "上次" + report.direction.title + "已核验" }
        return state.last.isEmpty ? "准备首次上传" : "已连接私有仓库"
    }
    private var description: String {
        if needsChoice { return "先在消息中心处理每个冲突，再继续同步。" }
        if !state.configured { return "可以先在本机查看和选择内容。只有确认上传后，才会将加密配置写入 GitHub 私库。" }
        if let text = model.draftDescription { return text + "。保存不会传输文件。" }
        return state.remote + (state.owner ? "  ·  主设备" : "  ·  已配对")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(title).font(.system(size: 22, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Text(description).foregroundStyle(.secondary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    HStack(spacing: 12) { actions }.padding(.top, 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RelayIllustration()
            }
            .padding(.horizontal, 23).padding(.vertical, 19)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [style.accent.opacity(0.025), style.accent.opacity(0.15)],
                                         startPoint: .leading, endPoint: .trailing))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(style.outline, lineWidth: 0.7)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("这台 Mac 上的内容").font(.headline)
                LocalLibrary()
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("同步范围").font(.headline)
                    Spacer()
                    Text("两个方向独立选择").font(.callout).foregroundStyle(.secondary)
                }
                Panel(padding: 6, spacing: 0) {
                    flowRow(.upload, model.uploads.count, model.uploads != model.catalog.savedUploads)
                    Divider().padding(.leading, 58)
                    flowRow(.download, model.downloads.count, model.downloads != model.catalog.savedDownloads)
                }
                if state.configured {
                    HStack {
                        Label(state.interval == 0 ? "仅手动下载" : "应用运行时每 \(state.interval) 分钟下载",
                              systemImage: "clock").foregroundStyle(.secondary)
                        Spacer()
                        Button("核验结果") { model.section = "核验结果" }.buttonStyle(RelayLinkStyle())
                        Button("管理设备") { model.section = "设备与设置" }.buttonStyle(RelayLinkStyle())
                    }.font(.callout)
                } else {
                    Label("账号和 Shell 默认不选。可以在「设备与设置」配对另一台 Mac。", systemImage: "lock")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 880).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var actions: some View {
        if needsChoice {
            Button("去消息中心") { model.section = "消息中心" }.buttonStyle(.borderedProminent)
        } else if model.dirty {
            Button("继续选择") { model.section = "同步范围" }.buttonStyle(.borderedProminent)
            Button("保存范围") { model.saveScope() }.disabled(!model.canEditScope || model.busy)
        } else if !state.configured {
            Button(model.github == nil ? "登录 GitHub" : "选择私有仓库") { model.section = "设备与设置" }
                .buttonStyle(.borderedProminent)
            Button("先预览本机") { model.openRange(.upload) }
        } else if incomplete {
            Button("查看核验结果") { model.section = "核验结果" }.buttonStyle(.borderedProminent)
        } else {
            ForEach(Direction.allCases) { flow in
                let empty = (flow == .upload ? model.uploads : model.downloads).isEmpty
                Button(empty ? "选择" + flow.title + "范围" : "预览" + flow.title) {
                    if empty { model.openRange(flow) } else { model.prepare(flow) }
                }.disabled(!empty && (model.busy || model.loggingIn))
            }
        }
    }

    private func flowRow(_ flow: Direction, _ count: Int, _ dirty: Bool) -> some View {
        Button { model.openRange(flow) } label: {
            HStack(spacing: 12) {
                Image(systemName: flow == .upload ? "icloud.and.arrow.up" : "icloud.and.arrow.down")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(style.accent)
                    .frame(width: 35, height: 35).background(style.selection, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(flow.scopeLabel).fontWeight(.medium)
                    Text(flow == .upload ? "选择要备份到私库的软件与配置" : "只恢复这台 Mac 需要的内容")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if dirty { Text("未保存").foregroundStyle(warningInk).font(.caption) }
                Text(count == 0 ? "选择范围" : "已选 \(count) 项").foregroundStyle(style.accent).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(12).contentShape(Rectangle())
        }
        .buttonStyle(RelayButtonStyle(highlight: true))
    }
}

private struct LocalLibrary: View {
    @Environment(Model.self) private var model
    @Environment(\.relay) private var style

    var body: some View {
        Panel(padding: 6, spacing: 0) {
            HStack(spacing: 4) {
                category("应用", "应用配置", "square.grid.2x2.fill", style.accent)
                Divider().frame(height: 38)
                category("软件清单", "软件清单", "shippingbox.fill", .orange)
                Divider().frame(height: 38)
                category("Skills", "Skills", "puzzlepiece.extension.fill", .teal)
                Divider().frame(height: 38)
                category("Profiles", "Profiles", "person.crop.rectangle.stack.fill", .indigo)
            }
        }
    }

    private func category(_ key: String, _ title: String, _ symbol: String, _ color: Color) -> some View {
        let groups = model.catalog.byKind[key] ?? []
        let detail: String
        if key == "软件清单" {
            if model.scanning { detail = "扫描中" }
            else if !model.scanIssue.isEmpty { detail = "待刷新" }
            else if model.lastScan == nil { detail = "预览清单" }
            else { detail = "\(model.localPackages.count) 个包" }
        } else {
            detail = model.loaded ? "\(groups.lazy.filter { $0.count > 0 }.count) 项" : "读取中"
        }
        return Button { model.openRange(.upload, tab: key) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(color).frame(height: 20)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }.padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(RelayButtonStyle(highlight: true))
        .help("查看本机" + title + "并选择上传范围")
    }
}
