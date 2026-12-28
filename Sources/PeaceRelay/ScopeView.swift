import SwiftUI
import AppKit

struct ScopeView: View {
    @Environment(\.relay) private var style
    @Environment(Model.self) private var model

    var body: some View {
        let key = model.filterKey
        let preferences = model.preferences
        let filter = Binding(get: { preferences[key] }, set: { preferences[key] = $0 })
        let rows = ScopeResults(model, filter: filter.wrappedValue)
        VStack(spacing: 0) {
            ScopeBar(filter: filter)
                .padding(.horizontal, 20).padding(.top, 13).padding(.bottom, 12)
            VStack(spacing: 0) {
                ScopeListHeader(results: rows, filter: filter.wrappedValue)
                Divider()
                if model.selection.contains("tools") && model.scopeTab == "软件清单" {
                    Button("已选择旧版整份清单 · 改为逐项选择") {
                        model.choose(["tools"], add: false)
                    }.buttonStyle(RelayLinkStyle()).padding(8)
                }
                if rows.ids.isEmpty {
                    NoResults(filter: filter).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScopeList(results: rows, position: preferences.position(for: key), filter: filter)
                        .id(key)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style.outline))
            .padding(.horizontal, 20)
            ScopeFooter()
        }
    }
}

private struct ScopeBar: View {
    @Environment(Model.self) private var model
    @Binding var filter: ScopeFilter
    private var localSoftware: Bool { model.scopeTab == "软件清单" && !model.browsingCloud }
    private var placeholder: String {
        switch model.scopeTab {
        case "软件清单": return "搜索软件或插件"
        case "Skills": return filter.prefix ? "输入 Skill 名称开头" : "搜索 Skill 名称"
        case "Profiles": return "搜索 Profile"
        default: return "搜索应用配置"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            SearchField(text: $filter.search, placeholder: placeholder, focusRequest: model.findRequest)
                .frame(minWidth: 140, maxWidth: .infinity).frame(height: 30)
                .id(model.filterKey)
            if model.scopeTab == "Skills" {
                Picker("匹配方式", selection: $filter.prefix) {
                    Text("前缀匹配").tag(true)
                    Text("包含关键词").tag(false)
                }.labelsHidden().frame(width: 108).help("按名称开头或关键词筛选")
            } else if model.scopeTab == "软件清单" {
                Picker("软件来源", selection: $filter.category) {
                    ForEach(ScopeCatalog.softwareKinds, id: \.self) { kind in
                        Text(ScopeCatalog.labels[kind] ?? kind).tag(kind)
                    }
                }.labelsHidden().frame(width: 133)
            }
            Toggle(isOn: $filter.selectedOnly) {
                Label("只看已选", systemImage: filter.selectedOnly ? "checkmark.circle.fill" : "checkmark.circle")
            }.toggleStyle(.button).help("仅显示当前方向已选的项目")
            if localSoftware { ScanControl() }
        }
    }
}

struct ScanControl: View {
    @Environment(Model.self) private var model
    var fromManager = false

    var body: some View {
        Group {
            if model.scanning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(model.scanStep).font(.callout).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button {
                    model.scanSoftware(showInManager: fromManager)
                } label: {
                    Label(model.lastScan == nil ? "预览本机软件" : "刷新本机软件", systemImage: "arrow.clockwise")
                }.disabled(model.loggingIn)
            }
        }
        .frame(width: 127, alignment: .trailing)
        .help("只在本机读取应用版本、Homebrew 和插件。扫描时仍可筛选和选择。")
    }
}

private struct ScopeListHeader: View {
    @Environment(Model.self) private var model
    let results: ScopeResults
    let filter: ScopeFilter

    var body: some View {
        HStack(spacing: 10) {
            let hasFilter = filter.hasFilters
            Text(hasFilter ? "匹配 \(results.ids.count) 项" : "共 \(results.ids.count) 项")
                .fontWeight(.medium).foregroundStyle(.primary)
            if results.checkedCount > 0 {
                Text("其中已选 \(results.checkedCount)").foregroundStyle(.secondary)
            }
            Spacer(minLength: 5)
            if model.scopeTab == "应用" {
                Text("展开可选择单个文件").foregroundStyle(.secondary)
            } else if !results.ids.isEmpty {
                Button("选中匹配项") { model.choose(results.unchecked, add: true) }
                    .disabled(!model.canEditScope || results.unchecked.isEmpty)
                Divider().frame(height: 12)
                Button("取消匹配项") { model.choose(results.ids, add: false) }
                    .disabled(!model.canEditScope || results.checkedCount == 0)
            }
            Divider().frame(height: 14)
            HStack(spacing: 2) {
                Button { model.undoSelection() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 26, height: 25).contentShape(Rectangle())
                }.accessibilityLabel("撤销选择").help("撤销上次" + model.direction.title + "范围的更改").disabled(!model.canUndo)
                Button { model.redoSelection() } label: {
                    Image(systemName: "arrow.uturn.forward").frame(width: 26, height: 25).contentShape(Rectangle())
                }.accessibilityLabel("重做选择").help("重做" + model.direction.title + "范围的更改").disabled(!model.canRedo)
            }
            .buttonStyle(RelayButtonStyle(highlight: true))
        }
        .buttonStyle(RelayLinkStyle())
        .font(.callout).monospacedDigit()
        .padding(.horizontal, 16).frame(height: 37)
        .background(.primary.opacity(0.025))
    }
}

private struct NoResults: View {
    @Environment(Model.self) private var model
    @Binding var filter: ScopeFilter
    @State private var copied = false

    var body: some View {
        if filter.hasFilters {
            ContentUnavailableView {
                Label(filter.selectedOnly && filter.search.isEmpty ? "当前没有已选项目" : "没有匹配项",
                      systemImage: "magnifyingglass")
            } description: {
                Text("换个关键词，或清除当前列表的筛选条件。")
            } actions: {
                Button("清除筛选") { filter.clear() }
            }
        } else if model.scopeTab == "Profiles" {
            ContentUnavailableView {
                Label("还没有可用的 Profile", systemImage: "person.crop.rectangle.stack")
            } description: {
                Text(model.browsingCloud ? "此快照没有可下载的 Profile。" :
                    "在 Profiles 目录下为每组配置建立单独的文件夹。")
            } actions: {
                if !model.browsingCloud {
                    Button(copied ? "已复制目录路径" : "复制 Profiles 目录路径") {
                        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
                        let path = URL(fileURLWithPath: home).appendingPathComponent(".config/kitmirror/profiles").path
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(path, forType: .string)
                    }
                }
            }
        } else if !model.browsingCloud && model.scanning && model.scopeTab == "软件清单" {
            ContentUnavailableView("正在读取本机软件", systemImage: "shippingbox")
        } else if !model.browsingCloud && model.scopeTab == "软件清单" {
            if model.lastScan != nil || !model.scanIssue.isEmpty {
                ContentUnavailableView("暂未找到可列出的软件", systemImage: "shippingbox",
                    description: Text("可点击「刷新本机软件」重新检查应用、Homebrew 和插件。"))
            } else {
                ContentUnavailableView("尚无软件清单", systemImage: "shippingbox",
                    description: Text("点击右上角「预览本机软件」，读取已安装的软件和插件。"))
            }
        } else {
            ContentUnavailableView(model.browsingCloud ? "云端暂无可下载项目" : "本机暂无可用项目",
                                   systemImage: "tray")
        }
    }
}

private struct ScopeFooter: View {
    @Environment(Model.self) private var model
    private var info: String {
        if !model.scanIssue.isEmpty && model.scopeTab == "软件清单" && !model.browsingCloud {
            return model.scanIssue + "请刷新重试。"
        }
        if model.savingScope { return "正在保存，可以继续选择" }
        if let draft = model.draftDescription { return draft + "，保存不会传输文件。" }
        if model.direction == .download && !model.browsingCloud { return "暂按本机目录选择，连接云端快照后可查看远端项目。" }
        if !model.banner.isEmpty && (model.report == nil || model.badgeReport != nil) { return model.banner }
        if model.scopeTab == "软件清单" && !model.browsingCloud && model.lastScan == nil && !model.scanning {
            return "预览本机软件可查看版本、Homebrew 和插件。"
        }
        if model.scopeTab == "Skills" { return "批量操作只影响当前匹配的 Skill。" }
        return model.browsingCloud ? "按已选范围下载。安装软件需单独确认。" : "两个方向独立保存。取消勾选会保留两端文件。"
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if model.savingScope {
                        ProgressView().controlSize(.mini).accessibilityLabel("正在保存")
                    } else if model.dirty {
                        Circle().fill(.orange).frame(width: 6, height: 6)
                            .accessibilityLabel("未保存")
                    }
                    Text(model.direction.title + "共选 \(model.selection.count) 项")
                        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                }
                Text(info).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true).help(info)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(model.browsingCloud ? "预览云端范围" : "预览本机文件") {
                model.inspect(model.selection.sorted())
            }.disabled(model.selection.isEmpty || model.busy || model.loggingIn)
            Button("取消更改") { model.restoreSelections() }
                .disabled(!model.dirty || !model.canEditScope || model.busy)
                .help("放弃两个方向尚未保存的修改")
            Button("保存范围") { model.saveScope() }
                .buttonStyle(.borderedProminent).disabled(!model.dirty || !model.canEditScope || model.busy)
                .help("保存两个方向的选择到这台 Mac  ⌘S")
        }.padding(.horizontal, 21).frame(minHeight: 72)
    }
}
