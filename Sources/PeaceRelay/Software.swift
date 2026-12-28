import SwiftUI

struct Software: View {
    @Environment(Model.self) private var model
    @Environment(\.relay) private var style
    @State private var ask = false
    @State private var question = ""
    @State private var command: [String] = []
    private let groups = ["formula", "cask", "codex", "claude", "gemini"]

    private func confirm(_ text: String, _ args: [String]) {
        question = text
        command = args
        ask = true
    }

    private func matches(_ name: String) -> Bool {
        model.softwareSearch.isEmpty || name.localizedCaseInsensitiveContains(model.softwareSearch)
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                SearchField(text: $model.softwareSearch, placeholder: "搜索软件或插件", focusRequest: model.findRequest)
                    .frame(minWidth: 160, maxWidth: .infinity).frame(height: 30)
                ScanControl(fromManager: true)
                Button("读取清单") { model.run(["packages"]) }
                    .help("读取这台 Mac 上已保存或下载的清单")
                    .disabled(model.busy || model.loggingIn)
                Menu {
                    Button("重新盘点本机") {
                        confirm("覆盖本机软件清单，不会上传。", ["inventory"])
                    }.disabled(model.scanning || model.busy || model.loggingIn)
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("更多清单操作")
            }
            HStack {
                Text(model.liveInventory ? "本机预览 · 只读" : "已保存的清单")
                    .font(.headline)
                Spacer()
                Button("选择同步范围") { model.openRange(model.direction, tab: "软件清单") }
                    .buttonStyle(RelayLinkStyle())
            }
            if !model.scanIssue.isEmpty && model.liveInventory {
                Text(model.scanIssue).font(.callout).foregroundStyle(warningInk)
            }
            if model.packages.isEmpty && (!model.liveInventory || model.installedVersions.isEmpty) {
                ContentUnavailableView(model.scanning ? "正在读取本机软件" : "尚未载入清单", systemImage: "shippingbox",
                   description: Text("预览本机已装的软件，或读取保存到本机的清单。"))
            } else {
                let apps = (model.catalog.byKind["应用"] ?? []).filter {
                    model.liveInventory && !model.appVersions($0.id, remote: false).isEmpty && matches($0.title)
                }
                let shown = groups.filter { (model.packages[$0] ?? []).contains(where: matches) }
                if apps.isEmpty && shown.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的软件", systemImage: "magnifyingglass")
                    } actions: {
                        if !model.softwareSearch.isEmpty {
                            Button("清除搜索") { model.softwareSearch = "" }
                        }
                    }
                } else {
                    List {
                        if !apps.isEmpty {
                            Section("应用与配置") {
                                ForEach(apps) { app in
                                    HStack {
                                        Text(app.title).fontWeight(.medium)
                                        Spacer()
                                        Text(model.appVersions(app.id, remote: false)).monospacedDigit().foregroundStyle(.secondary)
                                        Button("选择配置") { model.openRange(.upload, focus: app.id) }
                                    }.padding(.vertical, 4)
                                }
                            }
                        }
                        ForEach(shown, id: \.self) { kind in
                            Section(ScopeCatalog.labels[kind] ?? kind) {
                                ForEach((model.packages[kind] ?? []).filter(matches), id: \.self) { name in
                                    row(kind: kind, name: name)
                                }
                            }
                        }
                    }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            Text("插件缓存只说明曾下载。请在原应用确认是否已启用。Gemini 扩展仅供核对。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.alert("确认软件操作", isPresented: $ask) {
            Button("取消", role: .cancel) {}
            Button("确认") { model.run(command, success: "软件操作已完成") }
        } message: { Text(question) }
    }

    private func row(kind: String, name: String) -> some View {
        let key = "package:" + kind + "/" + name
        return HStack {
            Text(name).textSelection(.enabled).lineLimit(2)
            Spacer()
            if let version = model.snapshot.remote_versions[key] {
                Text("云端 " + (version == "unknown" ? "版本未知" : version)).foregroundStyle(.secondary)
            }
            if !model.liveInventory && (kind == "cask" || kind == "formula") {
                if model.snapshot.download.contains(key) && !model.dirty {
                    Button("核验并查看安装选项") { model.run(["verify", "download"]) }
                        .disabled(model.busy || model.loggingIn)
                } else {
                    Button("选择下载范围") { model.openRange(.download, tab: "软件清单") }
                }
            } else if kind != "gemini" && !model.liveInventory {
                Button("安装") {
                    confirm("安装 \(kind) 中的 \(name)？请确认软件来源可信，安装脚本可在本机执行。",
                            ["install", kind, name])
                }
            }
        }.frame(minHeight: style.density.rowHeight - 10)
    }
}
