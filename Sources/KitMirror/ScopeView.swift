import SwiftUI

struct ScopeView: View {
    @EnvironmentObject private var model: Model
    @State private var search = ""
    @State private var prefix = true
    @State private var chosenOnly = false
    @State private var expanded: Set<String> = []
    @State private var category = "全部"
    private let descriptions = [
        "codex":"命令行与桌面端 · 指令、快捷键、插件与 Hooks",
        "claude":"命令行与桌面端 · 全局指令、快捷键和 MCP",
        "peaceclaude":"外观、语言和各档案的 Claude 配置。保留本机代理与会话",
        "gemini":"应用设置、工具启用状态和全局指令",
        "agents":"共享 MCP 服务声明和全局规则",
        "shell":"启动脚本和环境变量，可能包含可执行内容",
        "accounts":"完整云账号文件，包含凭据。仅在确认有权分享时勾选"
    ]
    private var remote: Bool { model.direction == .download && model.snapshot.configured && !model.snapshot.last.isEmpty }
    private var tab: String { model.scopeTab }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var source: Set<String> { Set(remote ? model.snapshot.remote_files : model.snapshot.local_files) }

    private func matches(_ title: String) -> Bool {
        if query.isEmpty { return true }
        if tab == "Skills" && prefix { return title.lowercased().hasPrefix(query.lowercased()) }
        return title.localizedCaseInsensitiveContains(query)
    }
    private func children(_ key: String) -> [String] { model.snapshot.options[key] ?? [] }
    private func selected(_ key: String) -> Bool {
        model.selection.contains(key) || children(key).contains { model.selection.contains("file:" + $0) }
    }
    private func change(_ key: String, _ active: Bool) {
        var ids = model.selection
        for path in children(key) { ids.remove("file:" + path) }
        model.selection = ids
        model.choose([key], add: active)
    }
    private func changeFile(_ path: String, in key: String, _ active: Bool) {
        var ids = model.selection
        if ids.remove(key) != nil {
            for value in children(key) where source.contains(value) { ids.insert("file:" + value) }
        }
        if active { ids.insert("file:" + path) } else { ids.remove("file:" + path) }
        model.selection = ids
        if !active && !selected(key) { model.choose([key], add: false) }
    }

    private var groups: [Item] {
        let known = Set(model.snapshot.known)
        return model.snapshot.catalog.filter {
            guard $0.kind == tab && matches($0.title) && (!chosenOnly || selected($0.id)) else { return false }
            if tab == "应用" { return true }
            return selected($0.id) || (remote ? known.contains($0.id) : $0.count > 0)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var software: [String] {
        var choices = Set(model.selection.filter { $0.hasPrefix("package:") })
        if remote {
            choices.formUnion(model.snapshot.remote_software)
        } else {
            for (kind, names) in model.inventory {
                for name in names { choices.insert("package:" + kind + "/" + name) }
            }
        }
        return choices.filter {
            (category == "全部" || $0.hasPrefix("package:" + category + "/"))
            && matches(String($0.dropFirst(8))) && (!chosenOnly || model.selection.contains($0))
        }.sorted()
    }

    private var softwareApps: [Item] {
        guard category == "全部" || category == "应用" else { return [] }
        return model.snapshot.catalog.filter { item in
            guard ["codex", "claude", "gemini", "peaceclaude"].contains(item.id),
                  matches(item.title), !chosenOnly || selected(item.id) else { return false }
            return selected(item.id) || !model.appVersions(item.id, remote: remote).isEmpty ||
                children(item.id).contains(where: source.contains)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("同步方向", selection: $model.direction) {
                Text("↑  上传到云端  ·  \(model.uploads.count)").tag(Direction.upload)
                Text("↓  下载到本机  ·  \(model.downloads.count)").tag(Direction.download)
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
            HStack {
                Picker("分类", selection: $model.scopeTab) {
                    ForEach(["应用","软件清单","Skills","Profiles"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented).labelsHidden()
                Toggle("只看已选", isOn: $chosenOnly).toggleStyle(.checkbox)
            }
            HStack {
                if tab == "Skills" {
                    Picker("匹配", selection: $prefix) {
                        Text("前缀").tag(true)
                        Text("包含").tag(false)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 120)
                }
                TextField(tab == "Skills" && prefix ? "输入 Skill 名称开头" : "搜索" + tab, text: $search)
                    .textFieldStyle(.roundedBorder)
                if !search.isEmpty { Button("清空") { search = "" }.buttonStyle(.link) }
                if tab == "软件清单" {
                    Picker("来源", selection: $category) {
                        ForEach(["全部","应用","formula","cask","codex","claude","gemini"], id: \.self) { Text($0) }
                    }.labelsHidden().frame(width: 105)
                    if !remote {
                        Button("预览本机软件") { model.run(["inventory-preview", "--versions"]) }
                    }
                }
            }
            if model.direction == .download && !remote {
                Label("当前可先按本机目录选下载范围。连接并比较后显示云端项目。", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if tab == "软件清单" {
                let ids = software
                let apps = softwareApps
                bulk(apps.map(\.id) + ids)
                if model.selection.contains("tools") {
                    Button("已选择旧版整份清单 · 改为逐项选择") {
                        model.selection.remove("tools")
                    }.buttonStyle(.link)
                }
                Text(remote ? "展开应用选择要恢复的文件。安装需另行确认。" :
                        "点「预览本机软件」读取应用版本、Homebrew 和插件。展开应用可细选配置文件。")
                    .font(.callout).foregroundStyle(.secondary)
                list(empty: ids.isEmpty && apps.isEmpty, message: remote ? "云端暂无匹配的软件" : "没有匹配项，点「预览本机软件」刷新清单") {
                    ForEach(apps) { item in groupRow(item) }
                    ForEach(ids, id: \.self) { id in packageRow(id) }
                }
            } else {
                let items = groups
                if tab == "Skills" || tab == "Profiles" { bulk(items.map(\.id)) }
                list(empty: items.isEmpty, message: tab == "Profiles" ? "暂无匹配的可移植 Profile" : "没有匹配项目") {
                    ForEach(items) { item in groupRow(item) }
                }
            }
            controls
        }
        .onAppear {
            if let key = model.focusGroup {
                expanded = [key]
                search = model.snapshot.catalog.first(where: { $0.id == key })?.title ?? ""
                model.focusGroup = nil
            }
        }
        .onChange(of: tab) { _, _ in search = ""; chosenOnly = false; category = "全部" }
        .onChange(of: model.direction) { _, _ in chosenOnly = false }
        .sheet(item: $model.localFiles, onDismiss: { model.content = nil }) { files in
            ReviewFiles(files: files).environmentObject(model)
        }
    }

    @ViewBuilder private func list<Rows: View>(empty: Bool, message: String, @ViewBuilder rows: () -> Rows) -> some View {
        if empty {
            ContentUnavailableView(message, systemImage: "list.bullet.rectangle")
        } else {
            ScrollView {
                LazyVStack(spacing: 0, content: rows)
            }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private func bulk(_ ids: [String]) -> some View {
        let missing = ids.filter { !selected($0) }
        let count = ids.count - missing.count
        return HStack {
            Text("匹配 \(ids.count) 项 · 已选 \(count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button("选中匹配项") { model.choose(missing, add: true) }.disabled(missing.isEmpty)
            Button("取消匹配项") { model.choose(ids, add: false) }.disabled(count == 0)
        }
    }
    @ViewBuilder private func packageRow(_ id: String) -> some View {
        let parts = id.dropFirst(8).split(separator: "/", maxSplits: 1)
        HStack(spacing: 12) {
            Toggle("同步 " + String(parts.last ?? ""), isOn: Binding(
                get: { model.selection.contains(id) }, set: { change(id, $0) }))
                .toggleStyle(.checkbox).labelsHidden()
            Text(String(parts.last ?? "")).lineLimit(2)
            Spacer()
            if let version = model.snapshot.remote_versions[id] { Text(version).font(.callout).foregroundStyle(.secondary) }
            if let app = model.linkedApp(id) {
                Text("含 " + (model.snapshot.catalog.first { $0.id == app }?.title ?? app) + " 配置")
                    .font(.caption).foregroundStyle(accent)
            }
            Text(String(parts.first ?? "")).foregroundStyle(.secondary)
            Button("预览") {
                let linked = model.linkedApp(id).map { app in
                    children(app).map { "file:" + $0 }.filter { model.selection.contains($0) }
                } ?? []
                model.inspect([id] + linked)
            }.buttonStyle(.link)
        }.padding(.vertical, 10).padding(.horizontal, 14)
        Divider()
    }
    @ViewBuilder private func groupRow(_ item: Item) -> some View {
        let key = item.id
        let files = children(key)
        let full = model.selection.contains(key)
        let partial = !full && selected(key)
        let found = files.filter { source.contains($0) }.count
        let versions = model.appVersions(key, remote: remote)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Toggle("同步 " + item.title, isOn: Binding(get: { selected(key) }, set: { change(key, $0) }))
                    .labelsHidden().toggleStyle(.checkbox)
                Image(systemName: item.icon).foregroundStyle(key == "accounts" ? .orange : accent).frame(width: 20)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(item.title).fontWeight(.medium).lineLimit(2)
                        if partial { Text("部分已选").font(.caption).foregroundStyle(accent) }
                    }
                    if !versions.isEmpty {
                        Text((remote ? "云端 " : "本机 ") + versions).font(.callout.monospacedDigit()).foregroundStyle(accent)
                    }
                    Text(descriptions[key] ?? (remote ? "云端配置" : "本机 \(item.count) 个引用或来源"))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if !files.isEmpty {
                    Button("\(found) 个文件", systemImage: expanded.contains(key) ? "chevron.down" : "chevron.right") {
                        if !expanded.insert(key).inserted { expanded.remove(key) }
                    }.buttonStyle(.link)
                }
                Button(partial ? "预览已选" : "预览") {
                    let subset = files.map { "file:" + $0 }.filter { model.selection.contains($0) }
                    model.inspect(partial ? subset : [key])
                }.buttonStyle(.link)
            }
            if expanded.contains(key) {
                ForEach(files, id: \.self) { name in
                    HStack {
                        Toggle(name, isOn: Binding(get: { (full && source.contains(name)) || model.selection.contains("file:" + name) },
                                                   set: { changeFile(name, in: key, $0) }))
                            .toggleStyle(.checkbox).font(.system(.callout, design: .monospaced)).lineLimit(2)
                        Spacer()
                        if !source.contains(name) {
                            Text(remote ? "云端缺失" : "本机缺失").foregroundStyle(.secondary)
                        } else if key == "shell" || key == "accounts" {
                            Label("仅路径", systemImage: "lock").foregroundStyle(.secondary)
                        } else {
                            Button("查看内容") {
                                model.cloudPreview = remote
                                model.localFiles = LocalFiles(paths: [name])
                                model.openFile(name)
                            }.buttonStyle(.link)
                        }
                    }.padding(.leading, 32)
                }
            }
        }.padding(.vertical, 12).padding(.horizontal, 14)
        Divider()
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(model.dirty ? "有未保存的修改。保存只更新本机范围，不会上传或下载。" : "两个方向独立保存。取消勾选会保留两端现有文件。")
                .foregroundStyle(model.dirty ? Color.orange : Color.secondary).font(.callout)
            HStack {
                Text("已选 \(model.selection.count) 项").fontWeight(.medium)
                Spacer()
                Button(remote ? "预览云端范围" : "预览本机文件") { model.inspect(model.selection.sorted()) }
                    .disabled(model.selection.isEmpty)
                Button("取消更改") { model.restoreSelections() }.disabled(!model.dirty)
                Button("保存范围") { model.saveScope() }.buttonStyle(.borderedProminent).disabled(!model.dirty)
            }.controlSize(.large)
        }
    }
}

struct ReviewFiles: View {
    @EnvironmentObject private var model: Model
    let files: LocalFiles
    private func privatePath(_ value: String) -> Bool {
        (model.snapshot.options["accounts"] ?? []).contains(value)
        || (model.snapshot.options["shell"] ?? []).contains(value)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text((model.cloudPreview ? "云端预览" : "本机预览") + " · \(files.paths.count) 项").font(.title2.bold())
            Text("点文件名查看内容。已过滤常见敏感字段，仍请在私密环境中审阅。").foregroundStyle(.secondary)
            HStack(spacing: 0) {
                if files.paths.isEmpty {
                    ContentUnavailableView("没有可预览的文件", systemImage: "doc")
                } else {
                    List(files.paths, id: \.self) { name in
                        if privatePath(name) || name.hasPrefix("package:") {
                            Label(readablePath(name), systemImage: privatePath(name) ? "lock" : "shippingbox")
                        } else {
                            Button { model.openFile(name) } label: {
                                HStack { Text(name).multilineTextAlignment(.leading); Spacer(); Image(systemName: "chevron.right") }
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).foregroundStyle(model.content?.path == name ? accent : Color.primary)
                        }
                    }.frame(minWidth: 255)
                }
                if let detail = model.content {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail.path).fontWeight(.medium).lineLimit(3)
                        ScrollView {
                            Text(verbatim: detail.content).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if detail.truncated { Text("仅显示前 48,000 个字符").foregroundStyle(.orange) }
                    }.padding(14).frame(width: 420).transition(.move(edge: .trailing))
                }
            }.animation(.easeOut(duration: 0.18), value: model.content?.path)
            if !model.error.isEmpty { Text(model.error).foregroundStyle(.orange) }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("完成") { model.localFiles = nil }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 830, height: 515)
    }
}
