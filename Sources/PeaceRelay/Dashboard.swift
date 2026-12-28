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
    @FocusState private var focused: Bool
    @Namespace private var selection

    // The first window must not wait for the system icon service. Use a
    // small rendition from our own icon set and decode it only once.
    private static let mark: Image = {
        guard let url = Bundle.main.url(forResource: "SidebarIcon", withExtension: "png"),
              let icon = NSImage(contentsOf: url) else {
            return Image(systemName: "arrow.left.arrow.right.square.fill")
        }
        return Image(nsImage: icon)
    }()

    private static let order = ["概览", "应用", "软件清单", "Skills", "Profiles",
                                "消息中心", "活动记录", "核验结果", "软件管理", "设备与设置"]
    private var current: String { model.section == "同步范围" ? model.scopeTab : model.section }

    private func select(_ key: String) {
        if ["应用","软件清单","Skills","Profiles"].contains(key) {
            model.openRange(model.direction, tab: key)
        } else {
            model.section = key
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        guard let index = Self.order.firstIndex(of: current) else { return }
        if direction == .up && index > 0 { select(Self.order[index - 1]) }
        if direction == .down && index + 1 < Self.order.count { select(Self.order[index + 1]) }
    }

    private func caption(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.top, 13).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ key: String, _ symbol: String, count: Int = 0) -> some View {
        let active = key == current
        let title = key == "应用" ? "应用配置" : key
        return Button {
            focused = true
            select(key)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(active ? style.accent : Color.secondary)
                    .frame(width: 19)
                Text(title).fontWeight(active ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 2)
                if count > 0 {
                    Text("\(count)").font(.caption.weight(.medium)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.09), in: Capsule())
                }
            }
            .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(style.accent.opacity(style.increasedContrast ? 0.24 : 0.155))
                        .overlay {
                            if focused {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(style.accent.opacity(style.increasedContrast ? 0.95 : 0.43), lineWidth: 1)
                            }
                        }
                        .matchedGeometryEffect(id: "current", in: selection)
                }
            }
        }.buttonStyle(RelayButtonStyle(highlight: !active))
            .focusable(false)
            .accessibilityLabel(Text(title)).accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityValue(count == 0 ? "" : "\(count) 项待处理")
            .id(key)
    }

    private var navigation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row("概览", "rectangle.grid.2x2")
                    caption("同步范围")
                    row("应用", "square.grid.2x2")
                    row("软件清单", "shippingbox")
                    row("Skills", "puzzlepiece.extension")
                    row("Profiles", "person.crop.rectangle.stack")
                    caption("管理")
                    row("消息中心", "tray", count: model.snapshot.conflicts.count)
                    row("活动记录", "clock.arrow.circlepath")
                    row("核验结果", "checkmark.seal")
                    row("软件管理", "shippingbox.and.arrow.backward")
                    Divider().padding(.horizontal, 8).padding(.vertical, 7)
                    row("设备与设置", "gearshape")
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .animation(style.movement, value: current)
            }
            .scrollBounceBehavior(.basedOnSize)
            .focusable().focusEffectDisabled().focused($focused)
            .onMoveCommand(perform: move)
            .onChange(of: current) { _, key in proxy.scrollTo(key) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("侧栏")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Self.mark.resizable().interpolation(.high).frame(width: 33, height: 33)
                    .accessibilityHidden(true)
                Text("PeaceRelay").font(.system(size: 16, weight: .semibold))
            }.padding(.leading, 14).padding(.top, 8).padding(.bottom, 9)
            navigation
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
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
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
                .buttonStyle(RelayLinkStyle()).padding(.top, 8)
        }
        if !model.error.isEmpty || (!model.banner.isEmpty && model.section != "同步范围") {
            let warning = !model.error.isEmpty || model.report?.complete == false
            HStack(spacing: 8) {
                Image(systemName: warning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(warning ? warningInk : mintInk)
                Text(model.error.isEmpty ? model.banner : model.error)
                    .font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer()
                Button { model.error = ""; model.banner = "" } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("收起提示")
            }.padding(.horizontal, 22).padding(.top, 10)
        }
    }
}
