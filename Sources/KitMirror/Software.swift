import SwiftUI

struct Software: View {
    @EnvironmentObject private var model: Model
    @State private var search = ""
    @State private var ask = false
    @State private var question = ""
    @State private var command: [String] = []
    let groups = ["formula", "cask", "codex", "claude", "gemini"]

    private func confirm(_ text: String, _ args: [String]) {
        question = text
        command = args
        ask = true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("在「同步范围 → 软件清单」逐项选择软件，核对随附配置。插件缓存只说明曾下载，启用状态需在应用内确认。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("选择范围") { model.openRange(model.direction, tab: "软件清单") }
                Button("本机预览") { model.run(["inventory-preview", "--versions"], success: "仅在内存中展示名称和版本，未保存或上传") }.buttonStyle(.borderedProminent)
                Button("读取清单") { model.run(["packages"]) }
                Button("重新盘点本机") {
                    confirm("覆盖本机软件清单，不会上传。", ["inventory"])
                }
                TextField("筛选名称", text: $search).textFieldStyle(.roundedBorder)
            }
            if model.packages.isEmpty {
                ContentUnavailableView("尚未载入清单", systemImage: "shippingbox",
                   description: Text("安装前会逐项确认。Gemini 扩展只显示名称，请在可信来源核验安装地址。"))
            } else {
                List {
                    if model.liveInventory && !model.installedVersions.isEmpty {
                        Section("应用与配置") {
                            ForEach(model.snapshot.catalog.filter {
                                !model.appVersions($0.id, remote: false).isEmpty &&
                                    (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search))
                            }) { app in
                                HStack {
                                    Text(app.title).fontWeight(.medium)
                                    Spacer()
                                    Text(model.appVersions(app.id, remote: false)).monospacedDigit().foregroundStyle(.secondary)
                                    Button("选择配置") { model.openRange(.upload, focus: app.id) }
                                }
                            }
                        }
                    }
                    ForEach(groups, id: \.self) { kind in
                        Section(kind.capitalized) {
                            ForEach((model.packages[kind] ?? []).filter {
                                search.isEmpty || $0.localizedCaseInsensitiveContains(search)
                            }, id: \.self) { name in
                                HStack {
                                    Text(name).textSelection(.enabled)
                                    Spacer()
                                    let key = "package:" + kind + "/" + name
                                    if let version = model.snapshot.remote_versions[key] {
                                        Text("云端 " + (version == "unknown" ? "版本未知" : version)).foregroundStyle(.secondary)
                                    }
                                    if !model.liveInventory && (kind == "cask" || kind == "formula") {
                                        if model.snapshot.download.contains(key) && !model.dirty {
                                            Button("核验并查看安装选项") { model.run(["verify", "download"]) }
                                        } else {
                                            Button("选择下载范围") { model.openRange(.download, tab: "软件清单") }
                                        }
                                    } else if kind != "gemini" && !model.liveInventory {
                                        Button("安装") {
                                            confirm("安装 \(kind) 中的 \(name)？请确认软件来源可信，安装脚本可在本机执行。",
                                                    ["install", kind, name])
                                        }
                                    }
                                }.padding(.vertical, 3)
                            }
                        }
                    }
                }
            }
        }.alert("确认软件操作", isPresented: $ask) {
            Button("取消", role: .cancel) {}
            Button("确认") { model.run(command, success: "软件操作已完成") }
        } message: { Text(question) }
    }
}
