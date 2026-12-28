import SwiftUI
import AppKit

struct ScopeList: View {
    @Environment(Model.self) private var model
    let results: ScopeResults
    let position: ScopePosition
    @Binding var filter: ScopeFilter

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results.groups) { item in
                        GroupRow(item: item, expanded: Binding(
                            get: { filter.expanded.contains(item.id) },
                            set: { open in
                                if open { filter.expanded.insert(item.id) }
                                else { filter.expanded.remove(item.id) }
                            }))
                            .overlay(alignment: .bottom) { Divider().padding(.leading, 46) }
                            .id(item.id)
                    }
                    ForEach(results.packages, id: \.self) { id in
                        PackageRow(id: id)
                            .overlay(alignment: .bottom) { Divider().padding(.leading, 46) }
                            .id(id)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, 5)
            }
            .scrollPosition(id: Binding(get: { position.top }, set: { id in
                if let id, position.top != id { position.top = id }
            }), anchor: .top)
            .onChange(of: filter) { old, next in
                guard !old.sameQuery(as: next), let first = results.ids.first else { return }
                proxy.scrollTo(first, anchor: .top)
            }
        }
    }
}

private struct GroupRow: View {
    @Environment(Model.self) private var model
    @Environment(\.relay) private var style
    let item: Item
    @Binding var expanded: Bool
    @State private var hovering = false
    private var key: String { item.id }
    private var files: [String] { model.snapshot.options[key] ?? [] }
    private var source: Set<String> { model.browsingCloud ? model.catalog.cloud : model.catalog.local }
    private var selectedFiles: [String] { files.filter { model.selection.contains("file:" + $0) } }
    private var full: Bool { model.selection.contains(key) }
    private var partial: Bool { !full && !selectedFiles.isEmpty }
    private var simple: Bool { item.kind == "Skills" || item.kind == "Profiles" }
    private var checked: Bool { full || partial }
    // A group may be fully on, fully off, or restricted to specific files.
    // Use the native mixed checkbox without expanding a partial draft on render.
    private var groupBindings: [Binding<Bool>] {
        let update: (Bool) -> Void = { value in
            if full != value || partial { model.changeGroup(key, active: value) }
        }
        let whole = Binding(get: { full }, set: update)
        return partial ? [whole, Binding(get: { checked }, set: update)] : [whole]
    }
    private var sensitive: Bool { key == "shell" || key == "accounts" }
    private var versions: String { model.appVersions(key, remote: model.browsingCloud) }

    private var caption: String {
        if model.scopeTab == "软件清单" && !versions.isEmpty {
            return versions
        }
        switch key {
        case "codex": return "全局指令、快捷键、插件与 Hooks"
        case "claude": return "命令行与桌面端设置、全局指令、快捷键和 MCP"
        case "peaceclaude": return "外观、语言和各档案的 Claude 设置，保留本机代理与会话"
        case "gemini": return "应用设置、工具启用状态和全局指令"
        case "agents": return "共享 MCP 服务和全局规则"
        case "shell": return "启动脚本和环境变量，可能包含可执行内容"
        case "accounts": return "整份账号文件包含凭据，仅在有权分享时选择"
        default:
            if model.browsingCloud { return model.catalog.known.contains(key) ? "云端配置" : "云端缺失" }
            return item.count > 0 ? "\(item.count) 个引用或来源" : "本机缺失"
        }
    }

    private var fileTitle: String {
        ScopeFileSummary.label(files: files, available: source, selected: selectedFiles)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Toggle(sources: groupBindings, isOn: \.self) { Text(item.title) }
                    .toggleStyle(.checkbox).labelsHidden()
                    .accessibilityLabel("同步 " + item.title)
                    .accessibilityValue(partial ? "部分已选" : checked ? "已选" : "未选")
                    .accessibilityHint(Text(caption))
                    .disabled(!model.canEditScope)
                // The checkbox remains centered beside a two-line caption.
                // The entire label is also clickable, with a single VoiceOver target.
                Button { model.changeGroup(key, active: !full) } label: {
                    HStack(spacing: 10) {
                        GroupIcon(item: item)
                        if simple {
                            Text(item.title).lineLimit(1).truncationMode(.middle)
                                .help(item.title).fontWeight(checked ? .medium : .regular)
                            Spacer(minLength: 1)
                            Text(caption).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                                .layoutPriority(-1)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    Text(item.title).fontWeight(.semibold)
                                    if partial {
                                        Text("部分已选").font(.caption).foregroundStyle(.tint)
                                    }
                                    if sensitive {
                                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(warningInk)
                                            .accessibilityLabel("敏感配置")
                                    }
                                }
                                Text(caption).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true).help(caption)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(minHeight: simple ? style.density.rowHeight : style.density.groupHeight)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false).accessibilityHidden(true)
                    .disabled(!model.canEditScope)
                if !files.isEmpty {
                    Button {
                        withAnimation(style.movement) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(fileTitle).monospacedDigit()
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(expanded ? 90 : 0))
                        }.frame(minHeight: 28).padding(.horizontal, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(RelayButtonStyle(highlight: true)).foregroundStyle(expanded || partial ? style.accent : .secondary)
                    .font(.callout).help(expanded ? "收起配置文件" : "展开并选择配置文件")
                    .accessibilityLabel(item.title + "，" + fileTitle)
                    .accessibilityValue(expanded ? "已展开" : "已收起")
                }
                PreviewButton(title: partial ? "预览已选" : "预览", name: item.title) {
                    model.inspect(partial ? selectedFiles.map { "file:" + $0 } : [key])
                }.disabled(model.busy || model.loggingIn ||
                    (!files.isEmpty && !files.contains(where: source.contains) && !partial))
            }
            .padding(.horizontal, 15)
            .background(hovering ? Color.primary.opacity(0.04) : Color.clear)
            .background { (checked ? style.selection : Color.clear).animation(style.feedback, value: checked) }
            .animation(style.feedback, value: hovering)
            .onHover { hovering = $0 }
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(files, id: \.self) { name in
                        FileRow(name: name, key: key, available: source.contains(name), sensitive: sensitive)
                    }
                }
                .padding(.leading, 46).padding(.trailing, 15).padding(.vertical, 4)
                .background(.primary.opacity(0.026)).transition(.opacity)
            }
        }
    }
}

private struct FileRow: View {
    @Environment(\.relay) private var style
    @Environment(Model.self) private var model
    let name: String
    let key: String
    let available: Bool
    let sensitive: Bool
    private var chosen: Bool {
        (model.selection.contains(key) && available) || model.selection.contains("file:" + name)
    }

    var body: some View {
        HStack(spacing: 9) {
            let enabled = model.canEditScope && (available || chosen)
            Toggle(isOn: Binding(get: { chosen }, set: { model.changeFile(name, in: key, active: $0) })) {
                Text(verbatim: name)
            }
            .toggleStyle(.checkbox).labelsHidden().disabled(!enabled)
            .accessibilityLabel(Text(verbatim: name))
            // Disabled native checkboxes dim their entire label. Keep an unavailable
            // path legible, and make the space up to the preview action clickable.
            let path = Text(verbatim: name).font(.system(.callout, design: .monospaced)).lineLimit(2)
                .truncationMode(.middle).foregroundStyle(available ? Color.primary : .secondary)
                .frame(maxWidth: .infinity, minHeight: style.density == .regular ? 32 : 26, alignment: .leading)
                .contentShape(Rectangle()).help(name).accessibilityHidden(true)
            if enabled {
                Button { model.changeFile(name, in: key, active: !chosen) } label: { path }
                    .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
            } else {
                path
            }
            if !available {
                Text(model.browsingCloud ? "云端缺失" : "本机缺失").foregroundStyle(.secondary)
            } else if sensitive {
                Label("仅路径", systemImage: "lock").foregroundStyle(.secondary)
            } else {
                Button("查看内容") { model.inspect([], path: name) }
                    .buttonStyle(RelayLinkStyle()).disabled(model.busy || model.loggingIn)
            }
        }.font(.callout).frame(minHeight: style.density == .regular ? 32 : 26)
    }
}

@MainActor @Observable final class ApplicationIcons {
    private(set) var images: [String: NSImage] = [:]
    private var started = false

    func load() async {
        guard !started, !CommandLine.arguments.contains("--peacerelay-smoke") else { return }
        started = true
        images = await Task.detached(priority: .utility) {
            let appIDs = ["claude":"com.anthropic.claudefordesktop", "codex":"com.openai.codex",
                          "peaceclaude":"com.peaceclaude.launcher.app"]
            return appIDs.compactMapValues { id -> NSImage? in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }.value
    }
}

struct GroupIcon: View {
    @Environment(Model.self) private var model
    @Environment(\.relay) private var style
    let item: Item
    private var small: Bool { item.kind == "Skills" || item.kind == "Profiles" }
    private var color: Color {
        switch item.id {
        case "claude": return .orange
        case "gemini": return .indigo
        case "peaceclaude": return .teal
        case "codex", "shell": return .primary
        case "accounts": return .orange
        default: return style.accent
        }
    }

    var body: some View {
        Group {
            if small {
                Image(systemName: item.icon).foregroundStyle(.secondary).frame(width: 19)
            } else if let icon = model.icons.images[item.id] {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 34, height: 34)
            } else {
                Image(systemName: item.icon).font(.system(size: 16, weight: .medium))
                    .foregroundStyle(color).frame(width: 30, height: 30)
                    .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                    .frame(width: 34, height: 34)
            }
        }.accessibilityHidden(true)
    }
}

private struct PackageRow: View {
    @Environment(\.relay) private var style
    @Environment(Model.self) private var model
    @State private var hovering = false
    let id: String

    var body: some View {
        let parts = id.dropFirst(8).split(separator: "/", maxSplits: 1)
        let name = String(parts.last ?? "")
        let kind = String(parts.first ?? "")
        HStack(spacing: 13) {
            Toggle(isOn: Binding(get: { model.selection.contains(id) }, set: { model.choose([id], add: $0) })) {
                HStack(spacing: 10) {
                    Image(systemName: ["formula", "cask"].contains(kind) ? "shippingbox" : "puzzlepiece.extension")
                        .foregroundStyle(.secondary).frame(width: 19)
                    Text(verbatim: name).lineLimit(1).truncationMode(.middle).help(name)
                    if let app = model.linkedApp(id) {
                        Text("含 " + (model.catalog.titles[app] ?? app) + " 配置")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.padding(.leading, 6).frame(minHeight: style.density.rowHeight).contentShape(Rectangle())
            }.toggleStyle(.checkbox).accessibilityLabel("同步 " + name).disabled(!model.canEditScope)
            if let version = model.snapshot.remote_versions[id] {
                Text("云端 " + version).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(ScopeCatalog.labels[kind] ?? kind).font(.callout).foregroundStyle(.secondary)
            PreviewButton(title: "预览", name: name) {
                let linked = model.linkedApp(id).map { app in
                    (model.snapshot.options[app] ?? []).map { "file:" + $0 }.filter { model.selection.contains($0) }
                } ?? []
                model.inspect([id] + linked)
            }.disabled(model.busy || model.loggingIn)
        }.padding(.horizontal, 15)
            .background(hovering ? Color.primary.opacity(0.04) : Color.clear)
            .background {
                let checked = model.selection.contains(id)
                (checked ? style.selection : Color.clear).animation(style.feedback, value: checked)
            }
            .animation(style.feedback, value: hovering)
            .onHover { hovering = $0 }
    }
}

private struct PreviewButton: View {
    @Environment(\.relay) private var style
    let title: String
    let name: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "eye").font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? style.accent : .secondary)
                .frame(width: 29, height: 26)
                .background(hovering ? style.accent.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(RelayButtonStyle())
            .onHover { hovering = $0 }
            .accessibilityLabel(title + " " + name).help(title + " " + name)
    }
}
