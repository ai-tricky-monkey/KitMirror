import SwiftUI

private struct VersionRow: View {
    let item: AppVersion
    let direction: Direction
    let offerInstall: Bool
    @EnvironmentObject private var model: Model
    @State private var ask = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).fontWeight(.medium)
                Text("本机 \(item.local.isEmpty ? "缺失" : item.local)   ·   云端 \(item.remote.isEmpty ? "未记录" : item.remote)")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                if !item.identity.isEmpty {
                    Text(item.identity).font(.callout)
                        .foregroundStyle(item.account == "match" ? mintInk : Color.secondary)
                }
            }
            Spacer()
            if direction == .upload {
                Text(item.local.isEmpty ? "本机缺失" : "上传 \(item.local)").foregroundStyle(accent)
            } else {
                Text(item.result).foregroundStyle(item.state == "equal" ? mintInk : Color.orange)
                if offerInstall && item.installable {
                    Button("安装指定版本") { ask = true }
                }
                if let url = item.source, offerInstall && item.state != "equal" {
                    Link("原发布页", destination: url)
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
            if check.missing > 0 { Text("\(check.missing) 缺失").foregroundStyle(.orange) }
            if check.total == 0 {
                Text("未发现可迁移配置").foregroundStyle(.orange)
            } else {
                Text(isPreview ? "共 \(check.total) 项 · \(check.matched) 已一致" : "\(check.matched) / \(check.total) 项一致")
                    .monospacedDigit().foregroundStyle(check.passed ? mintInk : (isPreview ? accent : Color.orange))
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
    @EnvironmentObject private var model: Model
    let review: Review
    private var up: Bool { model.reviewDirection == .upload }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(up ? "上传预览" : "下载预览").font(.title.bold())
            Text("\(review.remote)   ·   \(review.rows.count) 个文件或软件变更   ·   \(review.devices.count) 台授权设备")
                .foregroundStyle(.secondary)
            if review.groups.contains("accounts") || review.checks.contains(where: { $0.group == "accounts" }) {
                Label("范围包含账号配置。所有已配对设备可解密整个快照。", systemImage: "key.fill").foregroundStyle(.orange)
            }
            if let count = review.conflicts, count > 0 {
                Label("\(count) 项冲突或删除需要单独确认，下载将跳过它们。", systemImage: "tray").foregroundStyle(.orange)
            }
            if review.checks.contains(where: { $0.total == 0 || $0.missing > 0 }) {
                Label("所选配置有缺失，展开下方项目查看。仅同步可用内容，核验将保留提示。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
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
                    ForEach(review.checks) { check in CheckRow(check: check, isPreview: true, direction: model.reviewDirection) }
                }
                Section("本次变更") {
                    if review.rows.isEmpty {
                        Text(up ? "仅软件版本或账号核对摘要发生变化。" : "没有待写入的文件。仍可核验本机安装和登录状态。")
                    }
                    ForEach(review.rows) { row in
                        HStack {
                            Text(row.title).foregroundStyle(row.state == "removed_local" ? .orange : accent)
                            Text(readablePath(row.path)).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
            }
            Text(up ? "只上传加密快照。预览后范围、设备或内容变化时将停止上传。"
                 : "先备份，再写入无冲突配置。软件安装和登录需单独确认，完成后会逐项核验。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("调整范围") { model.review = nil; model.openRange(model.reviewDirection) }
                Spacer()
                Button("取消") { model.review = nil }.keyboardShortcut(.cancelAction)
                Button(up ? "确认加密并上传" : "确认下载并核验") {
                    model.review = nil
                    model.run([up ? "push" : "pull", "--confirm", review.review], success: up ? "上传并核验完成" : "下载并核验完成")
                }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 760, height: 580)
    }
}

struct VerificationView: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("重新读取云端和本机，对照已保存的范围。").foregroundStyle(.secondary)
                Spacer()
                ForEach(Direction.allCases) { flow in
                    Button("核验" + flow.title) { model.run(["verify", flow.rawValue]) }
                        .disabled(model.dirty || !model.snapshot.configured ||
                                  (flow == .upload ? model.uploads : model.downloads).isEmpty)
                }
            }
            if let report = model.report, !model.dirty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Panel {
                            Label(report.direction.title + (report.complete ? "已核验" : "仍有待核对项"),
                                  systemImage: report.complete ? "checkmark.icloud.fill" : "exclamationmark.icloud")
                                .font(.title2.bold()).foregroundStyle(report.complete ? mintInk : Color.orange)
                            Text("已核对快照 \(report.revision) · 仅代表本次检查。").foregroundStyle(.secondary)
                            if report.direction == .download {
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
                                Button("查看下载的软件清单") { model.section = "软件清单"; model.run(["packages"]) }
                                    .disabled(!model.snapshot.remote_files.contains(".config/kitmirror/tools.json"))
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
                ContentUnavailableView("暂无核验结果", systemImage: "checkmark.seal",
                    description: Text("连接私库并保存范围后，可独立核验上传或下载。核验不会改写配置。"))
            }
        }
    }
}
