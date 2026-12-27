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
            Text("生成本机清单后，在同步范围中选择「软件清单」。插件缓存只能说明曾下载，不能说明已启用。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("本机预览") { model.run(["inventory-preview"], success: "仅在内存中展示名称，未保存或上传") }.buttonStyle(.borderedProminent)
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
                    ForEach(groups, id: \.self) { kind in
                        Section(kind.capitalized) {
                            ForEach((model.packages[kind] ?? []).filter {
                                search.isEmpty || $0.localizedCaseInsensitiveContains(search)
                            }, id: \.self) { name in
                                HStack {
                                    Text(name).textSelection(.enabled)
                                    Spacer()
                                    if kind != "gemini" && !model.liveInventory {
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
