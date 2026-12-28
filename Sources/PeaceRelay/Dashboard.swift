import SwiftUI

struct Dashboard: View {
    @Environment(Model.self) private var model
    private var inScope: Bool { model.section == "同步范围" }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 176, ideal: 202, max: 250)
        } detail: {
            VStack(spacing: 0) {
                StatusStrip()
                Group {
                    switch model.section {
                    case "同步范围": ScopeView()
                    case "设备与设置": ScrollView { SettingsView().padding(22) }
                    case "软件管理": Software().padding(20)
                    case "消息中心": Inbox().padding(22)
                    case "活动记录": ActivityView().padding(22)
                    case "核验结果": VerificationView().padding(22)
                    default: ScrollView { Overview().padding(24) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(minWidth: 646)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .top) {
                if model.busy && !model.savingScope && model.stage == nil {
                    ProgressView().controlSize(.small).progressViewStyle(.linear)
                        .allowsHitTesting(false).accessibilityLabel("正在读取")
                }
            }
            .navigationTitle(inScope ? model.scopeTitle : model.section)
            .toolbar {
                if inScope {
                    ToolbarItem(placement: .principal) {
                        DirectionPicker(direction: $model.direction, up: model.uploads.count, down: model.downloads.count)
                    }
                    ToolbarItem { Spacer() }
                }
                ToolbarItem(placement: .primaryAction) { CloudBadge() }
                if model.snapshot.configured {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            model.run(["plan"], success: "已比较，请查看消息中心")
                        } label: {
                            Label("比较", systemImage: "arrow.triangle.2.circlepath")
                        }.help("比较本机和云端").disabled(unavailable)
                        if inScope {
                            Button { model.prepare(model.direction) } label: {
                                Label("预览" + model.direction.title, systemImage: model.direction.symbol)
                            }.labelStyle(.titleAndIcon).disabled(unavailable || model.selection.isEmpty)
                        } else {
                            Button { model.prepare(.download) } label: {
                                Label("预览下载", systemImage: "icloud.and.arrow.down")
                            }.help("预览下载").disabled(unavailable)
                            Button { model.prepare(.upload) } label: {
                                Label("预览上传", systemImage: "icloud.and.arrow.up")
                            }.help("预览上传").disabled(unavailable)
                        }
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .task { await model.icons.load() }
        .sheet(item: $model.review) { review in
            ReviewSheet(review: review).environment(model)
        }
        .sheet(item: $model.localFiles) { files in
            ReviewFiles(files: files).environment(model)
        }
    }

    private var unavailable: Bool { model.busy || model.loggingIn || model.dirty }
}

private struct Sidebar: View {
    @Environment(Model.self) private var model
    @Environment(\.relay) private var style
    private let sections = [("应用", "应用配置", "square.grid.2x2"),
                            ("软件清单", "软件清单", "shippingbox"),
                            ("Skills", "Skills", "puzzlepiece.extension"),
                            ("Profiles", "Profiles", "person.crop.rectangle.stack")]
    private var selected: Binding<String?> {
        Binding {
            model.section == "同步范围" ? model.scopeTab : model.section
        } set: { page in
            guard let page else { return }
            if sections.contains(where: { $0.0 == page }) {
                model.openRange(model.direction, tab: page)
            } else {
                model.section = page
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 33, height: 33)
                    .accessibilityHidden(true)
                Text("PeaceRelay").font(.system(size: 16, weight: .semibold))
            }.padding(.leading, 14).padding(.top, 8).padding(.bottom, 9)
            List(selection: selected) {
                Label("概览", systemImage: "rectangle.grid.2x2").tag("概览")
                Section("同步范围") {
                    ForEach(sections, id: \.0) { key, label, icon in
                        Label(label, systemImage: icon).tag(key)
                    }
                }
                Section("管理") {
                    Label("消息中心", systemImage: "tray").badge(model.snapshot.conflicts.count).tag("消息中心")
                    Label("活动记录", systemImage: "clock.arrow.circlepath").tag("活动记录")
                    Label("核验结果", systemImage: "checkmark.seal").tag("核验结果")
                    Label("软件管理", systemImage: "shippingbox.and.arrow.backward").tag("软件管理")
                }
                Section {
                    Label("设备与设置", systemImage: "gearshape").tag("设备与设置")
                }
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, 32)
            .scrollContentBackground(.hidden)
            SettingsLink {
                HStack(spacing: 9) {
                    Image(systemName: "circle.lefthalf.filled").foregroundStyle(style.accent).frame(width: 20)
                    Text("外观")
                    Spacer()
                    Text("⌘ ,").font(.callout.monospaced()).foregroundStyle(.secondary)
                }.padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
            }
            .buttonStyle(RelayButtonStyle(highlight: true)).padding(.horizontal, 9).padding(.bottom, 8)
            .accessibilityLabel("外观设置").help("更改外观、强调色和列表密度  ⌘,")
            Divider().padding(.horizontal, 15)
            Button { model.section = "设备与设置" } label: {
                HStack(spacing: 9) {
                    Image(systemName: model.snapshot.configured ? "lock.icloud" : "laptopcomputer")
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.snapshot.configured ? "已连接私有仓库" : "仅限本机").font(.callout.weight(.medium))
                        Text(model.snapshot.configured ? model.snapshot.remote : "尚未上传任何内容")
                            .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(RelayButtonStyle(highlight: true)).padding(.horizontal, 17).padding(.vertical, 14)
            .help(model.snapshot.configured ? model.snapshot.remote : "登录 GitHub 并连接私有仓库")
        }
    }
}

private struct DirectionPicker: View {
    @Environment(\.relay) private var style
    @Binding var direction: Direction
    let up: Int
    let down: Int
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            choice(.upload, count: up)
            choice(.download, count: down)
        }
        .padding(3).background(.primary.opacity(0.068), in: Capsule())
        .animation(style.movement, value: direction)
        .fixedSize()
        .accessibilityElement(children: .contain)
    }

    private func choice(_ flow: Direction, count: Int) -> some View {
        let active = flow == direction
        return Button { direction = flow } label: {
            HStack(spacing: 5) {
                Image(systemName: flow == .upload ? "arrow.up" : "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                Text(verbatim: flow.scopeLabel).font(.system(size: 12, weight: active ? .semibold : .regular))
                Text("\(count)").font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(active ? style.accent : .secondary)
            }
            .frame(minWidth: 106, minHeight: 25)
            .padding(.horizontal, 4)
            .foregroundStyle(active ? .primary : .secondary)
            .background {
                if active {
                    Capsule().fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: .black.opacity(0.12), radius: 1.6, y: 0.7)
                        .matchedGeometryEffect(id: "direction", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("scope.direction." + flow.rawValue)
        .accessibilityLabel(Text(verbatim: flow.scopeLabel))
        .accessibilityValue("已选 \(count) 项")
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(flow.subtitle + (flow == .upload ? "  ⌘1" : "  ⌘2"))
    }
}

private struct StatusStrip: View {
    @Environment(Model.self) private var model
    var body: some View {
        if let stage = model.stage {
            VStack(alignment: .leading, spacing: 5) {
                Text(stage.title).font(.callout)
                ProgressView(value: Double(stage.completed), total: Double(stage.total))
                    .accessibilityLabel(stage.title)
            }.padding(.horizontal, 22).padding(.top, 9)
        }
        if model.dirty && !model.savingScope && model.section != "同步范围" {
            Button("同步范围尚未保存，返回检查") { model.section = "同步范围" }
                .buttonStyle(.link).padding(.top, 8)
        }
        if !model.error.isEmpty || (!model.banner.isEmpty && model.section != "同步范围") {
            let warning = !model.error.isEmpty || model.report?.complete == false
            HStack(spacing: 8) {
                Image(systemName: warning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(warning ? Color.orange : mintInk)
                Text(model.error.isEmpty ? model.banner : model.error)
                    .font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer()
                Button { model.error = ""; model.banner = "" } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("收起提示")
            }.padding(.horizontal, 22).padding(.top, 10)
        }
    }
}
