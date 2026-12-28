import SwiftUI

private struct TransferSummary: View {
    let applications: [AppVersion]
    let checks: [FileCheck]
    let direction: Direction
    let preview: Bool

    var body: some View {
        let files = checks.filter { $0.group != "tools" }
        let total = files.reduce(0) { $0 + $1.total }
        let matched = files.reduce(0) { $0 + $1.matched }
        let excluded = files.reduce(0) { $0 + $1.excluded }
        let missing = applications.filter { $0.state == "missing" }.count
        let upgrade = applications.filter { $0.state == "upgrade" }.count
        let equal = applications.filter { $0.state == "equal" }.count
        let unavailable = files.filter { $0.total == 0 || $0.missing > 0 }.count
        let fileCounts = HStack(spacing: 14) {
            if !files.isEmpty {
                Label(preview ? "选中 \(total) 个文件" : "配置与 Skill  \(matched)/\(total) 一致", systemImage: "doc.on.doc")
                if excluded > 0 { Text("\(excluded) 个文件未选").foregroundStyle(.secondary) }
                if unavailable > 0 { Text("\(unavailable) 组缺失").foregroundStyle(warningInk) }
            }
        }
        let appCounts = HStack(spacing: 14) {
            if direction == .download {
                if missing > 0 { Text("\(missing) 项待安装").foregroundStyle(warningInk) }
                if upgrade > 0 { Text("\(upgrade) 项待升级").foregroundStyle(warningInk) }
                if equal > 0 { Text("\(equal) 项版本一致").foregroundStyle(mintInk) }
            } else if !applications.isEmpty {
                Text("核对 \(applications.count) 项软件版本")
            }
        }
        // The preview sheet has a fixed width. Let its text wrap naturally
        // without asking the sheet to size competing layouts during presentation.
        let inline = HStack(spacing: 14) { fileCounts; appCounts }
        Group {
            if preview {
                inline
            } else {
                ViewThatFits(in: .horizontal) {
                    inline
                    VStack(alignment: .leading, spacing: 7) { fileCounts; appCounts }
                }
            }
        }
        .font(.callout.weight(.medium).monospacedDigit())
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct VersionRow: View {
    @Environment(\.relay) private var style
    let item: AppVersion
    let direction: Direction
    let offerInstall: Bool
    @Environment(Model.self) private var model
    @State private var ask = false

    var body: some View {
        HStack(spacing: 12) {
            let product = item.key.replacingOccurrences(of: "-desktop", with: "")
            if ScopeCatalog.apps.contains(product) {
                GroupIcon(item: Item(id: product, title: item.title, count: 1))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).fontWeight(.medium)
                Text("本机 \(item.local.isEmpty ? "缺失" : item.local)   ·   云端 \(item.remote.isEmpty ? "未记录" : item.remote)")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                if !item.identity.isEmpty && (direction == .download || item.account != "manual") {
                    Text(item.identity).font(.callout)
                        .foregroundStyle(item.account == "match" ? mintInk : Color.secondary)
                }
            }
            Spacer()
            if direction == .upload {
                if item.local.isEmpty || item.local == "unknown" {
                    Text(item.local.isEmpty ? "本机缺失" : "版本待核对").foregroundStyle(warningInk)
                } else if offerInstall {
                    Text(item.result).foregroundStyle(item.state == "equal" ? mintInk : warningInk)
                } else {
                    Text("上传 \(item.local)").foregroundStyle(style.accent)
                }
            } else {
                Text(item.result).foregroundStyle(item.state == "equal" ? mintInk : warningInk)
                if offerInstall && item.installable {
                    Button("安装指定版本") { ask = true }.disabled(model.busy || model.loggingIn)
                }
                if let url = item.source, offerInstall && item.state != "equal" {
                    Link("原发布页", destination: url).foregroundStyle(style.accent)
                }
            }
        }.padding(.vertical, 4)
        .alert("安装 \(item.title) \(item.remote)？", isPresented: $ask) {
            Button("取消", role: .cancel) {}
            Button("确认安装") {
                model.run(["install-version", item.key, "--confirm-version", item.remote],
                          success: "已安装指定版本并核验下载范围")
            }
        } message: {
            Text(item.key.hasPrefix("package:") ? "仅当 Homebrew 提供对应版本时安装。安装可能执行脚本，不自动降级。" :
                 "从 npm 官方仓库安装指定版本，可能运行安装脚本。保留其他渠道管理的现有命令，不自动降级。")
        }
    }
}

private struct CheckRow: View {
    @Environment(\.relay) private var style
    let check: FileCheck
    let isPreview: Bool
    let direction: Direction

    private func status(_ item: CheckedFile) -> String {
        switch item.state {
        case "excluded": return "未选"
        case "missing": return direction == .upload ? "本机缺失" : "云端缺失"
        case "equal": return "一致"
        default: return isPreview ? "有差异" : "未一致"
        }
    }

    private var summary: some View {
        HStack(spacing: 8) {
            Text(check.title).lineLimit(2)
            Spacer()
            if check.excluded > 0 { Text("\(check.excluded) 未选").foregroundStyle(.secondary) }
            if check.missing > 0 { Text("\(check.missing) 缺失").foregroundStyle(warningInk) }
            if check.total == 0 {
                Text("未发现可迁移配置").foregroundStyle(warningInk)
            } else {
                Text(isPreview ? "共 \(check.total) 项 · \(check.matched) 已一致" : "\(check.matched) / \(check.total) 项一致")
                    .monospacedDigit().foregroundStyle(check.passed ? mintInk : (isPreview ? style.accent : warningInk))
            }
        }
    }

    var body: some View {
        if check.items.isEmpty {
            summary
        } else {
            DisclosureGroup {
                ForEach(check.items) { item in
                    HStack(alignment: .top) {
                        Text(readablePath(item.path)).font(.callout.monospaced()).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Text(status(item)).font(.callout).fixedSize()
                            .foregroundStyle(item.state == "missing" ? Color.orange : Color.secondary)
                    }.padding(.vertical, 3)
                }
            } label: { summary }
        }
    }
}

struct ReviewSheet: View {
    @Environment(\.relay) private var style
    @Environment(Model.self) private var model
    let review: Review
    private var up: Bool { model.reviewDirection == .upload }
    private var deletions: Int { review.rows.filter { $0.state == "removed_local" }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(up ? "上传预览" : "下载预览").font(.title.bold())
            Text("\(review.remote)   ·   \(review.rows.count) 项文件或清单变更   ·   \(review.devices.count) 台授权设备")
                .foregroundStyle(.secondary)
            TransferSummary(applications: review.applications, checks: review.checks, direction: model.reviewDirection, preview: true)
            if up && deletions > 0 {
                Label("确认上传将从云端快照移除 \(deletions) 个本机已删除的文件。", systemImage: "trash").foregroundStyle(warningInk)
            }
            if review.groups.contains("accounts") || review.checks.contains(where: { $0.group == "accounts" }) {
                Label("范围包含账号配置。所有已配对设备可解密整个快照。", systemImage: "key.fill").foregroundStyle(warningInk)
            }
            if let count = review.conflicts, count > 0 {
                Label("\(count) 项冲突或删除需要单独确认，下载将跳过它们。", systemImage: "tray").foregroundStyle(warningInk)
            }
            if review.checks.contains(where: { $0.total == 0 || $0.missing > 0 }) {
                Label("所选配置有缺失，展开下方项目查看。仅同步可用内容，核验将保留提示。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(warningInk).fixedSize(horizontal: false, vertical: true)
            }
            List {
                if !review.applications.isEmpty {
                    Section("软件与版本") {
                        ForEach(review.applications) { item in
                            VersionRow(item: item, direction: model.reviewDirection, offerInstall: false)
                        }
                    }
                }
                Section("配置和 Skill") {
                    ForEach(review.checks) { check in
                        CheckRow(check: check, isPreview: true, direction: model.reviewDirection)
                    }
                }
                Section("本次变更") {
                    if review.rows.isEmpty {
                        Text(up ? "仅软件版本或账号核对摘要发生变化。" : "没有待写入的文件。仍可核验本机安装和登录状态。")
                    }
                    ForEach(review.rows) { row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.title).foregroundStyle(row.state == "removed_local" ? warningInk : style.accent)
                                .fixedSize()
                            Text(readablePath(row.path)).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 34)
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(up ? "只上传加密快照。预览后范围、设备或内容变化时将停止上传。"
                 : "先备份，再写入无冲突配置。软件安装和登录需单独确认，完成后会逐项核验。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("调整范围") { model.adjustReviewScope() }
                Spacer()
                Button("取消") { model.review = nil }.keyboardShortcut(.cancelAction)
                Button(up ? "确认加密并上传" : "确认下载并核验") {
                    model.review = nil
                    model.run([up ? "push" : "pull", "--confirm", review.review], success: up ? "上传并核验完成" : "下载并核验完成")
                }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 760, height: 600).background(Color(nsColor: .windowBackgroundColor))
    }
}

struct VerificationView: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.snapshot.configured {
                HStack {
                    Text("重新读取云端和本机，对照已保存的范围。").foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    ForEach(Direction.allCases) { flow in
                        Button("核验" + flow.title) { model.run(["verify", flow.rawValue]) }
                            .disabled(model.busy || model.loggingIn || model.dirty ||
                                      (flow == .upload ? model.uploads : model.downloads).isEmpty)
                    }
                }
            }
            if let report = model.report, !model.dirty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Panel {
                            Label(report.direction.title + (report.complete ? "已核验" : "仍有待核对项"),
                                  systemImage: report.complete ? "checkmark.icloud.fill" : "exclamationmark.icloud")
                                .font(.title2.bold()).foregroundStyle(report.complete ? mintInk : warningInk)
                            TransferSummary(applications: report.applications, checks: report.checks, direction: report.direction, preview: false)
                            Text("已核对快照 \(report.revision) · 仅代表本次检查。").foregroundStyle(.secondary)
                            if report.direction == .download && report.applications.contains(where: {
                                $0.state != "equal" || !["match", "unneeded"].contains($0.account)
                            }) {
                                Text("版本缺失或登录待检查时，请完成安装、在应用里验证账号后重新核验。没有登录查询接口的应用保留人工核对提示。")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if !report.applications.isEmpty {
                            Panel {
                                Text("软件和登录状态").font(.headline)
                                ForEach(report.applications) { item in
                                    VersionRow(item: item, direction: report.direction, offerInstall: true)
                                    Divider()
                                }
                                if report.direction == .download && model.snapshot.remote_files.contains(".config/kitmirror/tools.json") {
                                    Button("查看下载的软件清单") { model.section = "软件管理"; model.run(["packages"]) }
                                }
                            }
                        }
                        Panel {
                            Text("配置内容").font(.headline)
                            ForEach(report.checks) { check in CheckRow(check: check, isPreview: false, direction: report.direction) }
                            if !report.discrepancies.isEmpty {
                                Divider()
                                ForEach(report.discrepancies, id: \.self) { path in
                                    Text(readablePath(path)).font(.callout.monospaced()).textSelection(.enabled)
                                }
                                Button("查看消息中心") { model.section = "消息中心" }
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView {
                    Label(model.dirty ? "同步范围已更改" : "暂无核验结果", systemImage: "checkmark.seal")
                } description: {
                    Text(model.dirty ? "保存或取消更改后，再按方向核验。" : "连接私库并保存范围后，可独立核验上传或下载。核验不会改写配置。")
                } actions: {
                    if model.dirty || model.snapshot.configured {
                        Button("查看同步范围") { model.openRange(model.direction, tab: model.scopeTab) }
                    } else {
                        Button("设备与设置") { model.section = "设备与设置" }
                    }
                }
            }
        }
    }
}
