import SwiftUI

@MainActor final class FileReader: ObservableObject {
    @Published var paths: [String] = []
    @Published var selected: String?
    @Published var content: FilePreview?
    @Published var error = ""
    @Published var listing = true
    @Published var loading = false

    private var remote = false
    private var pending: String?
    private var closed = false
    private struct Result: Decodable {
        let paths: [String]?
        let error: String?
    }

    func start(_ request: LocalFiles) async {
        remote = request.remote
        defer { listing = false }
        if let value = request.path {
            paths = [value]
            selected = value
            return
        }
        let args = ["inspect"] + (remote ? ["--remote"] : []) + request.keys
        do {
            let data = try await Task.detached { try Command.run(args) }.value
            guard !closed else { return }
            let result = try JSONDecoder().decode(Result.self, from: data)
            paths = result.paths ?? []
            error = result.error ?? ""
            if error.isEmpty { selected = paths.first }
        } catch {
            self.error = "无法列出文件，请重新预览。"
        }
    }

    /// Only the latest selection may update the inspector. Remote reads share
    /// the vault lock, so coalesce quick arrow-key changes instead of competing.
    func select(_ requested: String?) {
        pending = requested
        content = nil
        error = ""
        guard !closed, !loading, requested != nil else { return }
        loading = true
        Task {
            defer { loading = false }
            while !closed, let path = pending {
                pending = nil
                let args = ["review-file", path] + (remote ? ["--remote"] : [])
                do {
                    let data = try await Task.detached { try Command.run(args) }.value
                    guard !closed, selected == path, pending == nil else { continue }
                    if let message = try JSONDecoder().decode(Result.self, from: data).error {
                        error = message
                    } else {
                        let result = try JSONDecoder().decode(FilePreview.self, from: data)
                        if result.path == selected { content = result }
                    }
                } catch {
                    if selected == path { self.error = "无法读取此文件，请重试。" }
                }
            }
        }
    }

    func close() {
        closed = true
        content = nil
        pending = nil
    }
}

struct ReviewFiles: View {
    @Environment(Model.self) private var model
    @StateObject private var reader = FileReader()
    @State private var search = ""
    @State private var findRequest = 0
    let files: LocalFiles

    private var matches: [String] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return reader.paths }
        return reader.paths.filter { readablePath($0).localizedCaseInsensitiveContains(term) }
    }

    private func privatePath(_ value: String) -> Bool {
        (model.snapshot.options["accounts"] ?? []).contains(value)
        || (model.snapshot.options["shell"] ?? []).contains(value)
    }

    private func readable(_ path: String) -> Bool {
        !privatePath(path) && !path.hasPrefix("package:")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(files.remote ? "云端预览" : "本机预览", systemImage: files.remote ? "icloud" : "macbook")
                    .font(.title3.weight(.semibold))
                if reader.listing { ProgressView().controlSize(.small) }
                else {
                    Text(search.isEmpty ? "\(reader.paths.count) 项" : "\(matches.count) / \(reader.paths.count) 项")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { model.localFiles = nil }.keyboardShortcut(.defaultAction)
            }.padding(16)
            Divider()
            if reader.listing {
                ProgressView("正在列出文件").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if reader.paths.isEmpty {
                ContentUnavailableView(reader.error.isEmpty ? "没有可预览的文件" : reader.error, systemImage: "doc")
            } else {
                HSplitView {
                    VStack(spacing: 0) {
                        if reader.paths.count > 1 {
                            SearchField(text: $search, placeholder: "筛选文件路径", focusRequest: findRequest)
                                .frame(height: 30).padding(10)
                        }
                        pathList
                    }
                    .frame(minWidth: 245, idealWidth: 295, maxWidth: 380)
                    inspector.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            Divider()
            Label("常见敏感行已隐藏，请在私密环境中审阅。账号和 Shell 只显示路径。",
                  systemImage: "lock.shield").font(.callout).foregroundStyle(.secondary).padding(13)
        }
        .frame(minWidth: 760, idealWidth: 830, minHeight: 458, idealHeight: 535)
        .task { await reader.start(files) }
        .onChange(of: reader.selected) { _, path in
            reader.select(path.flatMap { readable($0) ? $0 : nil })
        }
        .onChange(of: model.findRequest) { _, _ in findRequest += 1 }
        .onChange(of: search) { _, _ in
            let found = matches
            if let current = reader.selected, found.contains(current) { return }
            reader.selected = found.first
        }
        .onDisappear { reader.close() }
        .onExitCommand {
            if !search.isEmpty { search = "" }
            else { model.localFiles = nil }
        }
    }

    private var pathList: some View {
        List(matches, id: \.self, selection: $reader.selected) { name in
            let icon = privatePath(name) ? "lock" : name.hasPrefix("package:") ? "shippingbox" : "doc.text"
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text((readablePath(name) as NSString).lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                    Text(readablePath(name)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle)
                }
            }.frame(minHeight: 37).contentShape(Rectangle()).tag(name).help(readablePath(name))
        }
        .listStyle(.sidebar)
        .overlay {
            if matches.isEmpty {
                VStack(spacing: 10) {
                    Text("没有匹配的文件").foregroundStyle(.secondary)
                    Button("清除筛选") { search = "" }
                }
            }
        }
    }

    @ViewBuilder private var inspector: some View {
        if let name = reader.selected {
            if !readable(name) {
                ContentUnavailableView(privatePath(name) ? "受保护的文件" : "软件清单条目",
                                       systemImage: privatePath(name) ? "lock.fill" : "shippingbox",
                                       description: Text(readablePath(name)))
            } else if let file = reader.content, file.path == name {
                VStack(alignment: .leading, spacing: 12) {
                    Text(readablePath(file.path)).fontWeight(.medium).lineLimit(3).truncationMode(.middle)
                        .textSelection(.enabled).help(readablePath(file.path))
                    Divider()
                    ScrollView {
                        Text(verbatim: file.content).font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.id(name)
                    if file.truncated { Text("仅显示前 48,000 个字符").foregroundStyle(.orange) }
                }.padding(16)
            } else if !reader.error.isEmpty {
                ContentUnavailableView {
                    Label(reader.error, systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("重试") { reader.select(name) }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(readablePath(name)).fontWeight(.medium).lineLimit(3).truncationMode(.middle)
                    Divider()
                    ProgressView("正在读取文件").frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(16)
            }
        } else {
            ContentUnavailableView("选择文件查看内容", systemImage: "doc.text.magnifyingglass",
                                   description: Text("可用方向键在左侧切换文件。"))
        }
    }
}
