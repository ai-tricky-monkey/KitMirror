import SwiftUI
import AppKit

extension Model {
    func login() {
        guard !loggingIn, !busy else { return }
        error = ""
        github = nil
        loginCode = ""
        do {
            let p = try Command.process(["login"])
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try p.run()
            loggingIn = true
            loginTask = p
            Task.detached { [weak self] in
                var buffer = ""
                while true {
                    let data = pipe.fileHandleForReading.availableData
                    if data.isEmpty { break }
                    buffer = String((buffer + String(decoding: data, as: UTF8.self)).suffix(2000))
                    if let match = buffer.range(of: #"[A-Z0-9]{4}-[A-Z0-9]{4}"#, options: .regularExpression) {
                        let code = String(buffer[match])
                        await self?.receiveLoginCode(code, for: p)
                        buffer = ""
                    }
                }
                p.waitUntilExit()
                await self?.finishLogin(p)
            }
        } catch { self.error = "无法启动 GitHub 登录，请先安装 GitHub CLI。" }
    }

    private func receiveLoginCode(_ code: String, for p: Process) {
        if loginTask === p { loginCode = code }
    }

    private func finishLogin(_ p: Process) {
        guard loginTask === p else { return }
        loginTask = nil
        loggingIn = false
        loginCode = ""
        if p.terminationStatus == 0 { run(["repositories", "--source", "app"]) }
        else { error = "GitHub 登录未完成。请检查 GitHub CLI 安装和浏览器授权后重试。" }
    }

    func cancelLogin() {
        if let p = loginTask, p.isRunning { p.terminate() }
        loginTask = nil
        loggingIn = false
        loginCode = ""
    }
}

struct GitHubSetup: View {
    @Environment(Model.self) private var model
    static let defaultRepository = "PeaceRelay-vault"
    @State private var askCreate = false
    private let deviceURL = URL(string: "https://github.com/login/device")!

    @Environment(\.relay) private var style
    var body: some View {
        Prerequisites()
        Panel {
            if model.loggingIn {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.loginCode.isEmpty ? "正在等待 GitHub…" : "到 GitHub 设备登录页输入一次性验证码")
                    Spacer()
                    Button("取消登录") { model.cancelLogin() }
                }
                if !model.loginCode.isEmpty {
                    HStack(spacing: 12) {
                        Text(model.loginCode).font(.title2.monospaced()).textSelection(.enabled)
                        Link("打开 GitHub 验证页", destination: deviceURL)
                    }
                }
            } else if let session = model.github {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 32))
                        .symbolRenderingMode(.hierarchical).foregroundStyle(style.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("@" + session.github.login).font(.headline).lineLimit(1).truncationMode(.middle)
                        Label("已登录 GitHub", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary).font(.callout)
                    }
                    Spacer(minLength: 8)
                    Button { model.run(["repositories", "--source", session.source]) } label: {
                        Label("刷新列表", systemImage: "arrow.clockwise")
                    }.disabled(model.busy)
                    Menu {
                        Button("登录其他账号") { model.login() }
                        cliButton
                    } label: { Label("切换账号", systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize().disabled(model.busy).accessibilityLabel("切换账号")
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle").font(.system(size: 32)).foregroundStyle(style.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("GitHub 账号").font(.headline)
                        Text("登录后选择或创建私有仓库。登录不会上传配置。")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Button("登录 GitHub") { model.login() }.buttonStyle(.borderedProminent)
                        .controlSize(.large).disabled(model.busy)
                }
                Divider()
                HStack(spacing: 14) {
                    Button("恢复上次登录") { model.run(["repositories", "--source", "app"]) }
                    cliButton
                }.buttonStyle(RelayLinkStyle()).disabled(model.busy)
                Text("使用独立的 GitHub CLI 配置目录。钥匙串不可用时，凭据可能保存在该目录。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let session = model.github {
            repository(session)
        }
    }

    private var cliButton: some View {
        Button("使用本机 GitHub CLI 账号") {
            guard !model.busy else { return }
            model.github = nil
            model.run(["repositories", "--source", "cli"])
        }
    }

    @ViewBuilder private func repository(_ session: GitHubList) -> some View {
        @Bindable var form = model.setup
        let repos = session.repositories ?? []
        let name = form.newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = ["--source", session.source, "--account", String(session.github.id)]
        let showCreate = !form.isJoining && (form.creating || repos.isEmpty)
        let taken = repos.contains { $0.lowercased() == (session.github.login + "/" + name).lowercased() }
        Panel {
            Label("选择私有仓库", systemImage: "lock.shield").font(.headline)
            HStack(spacing: 12) {
                deviceOption(joining: false)
                deviceOption(joining: true)
            }
            Divider()
            if showCreate {
                HStack {
                    Text(session.github.login + " /").foregroundStyle(.secondary)
                    TextField("新私库名称", text: $form.newName).textFieldStyle(.roundedBorder)
                    if !repos.isEmpty {
                        Button("使用已有私库") { form.creating = false }
                    }
                }
                if taken {
                    Text("已有同名仓库，可以直接选择它。").font(.callout).foregroundStyle(warningInk)
                }
                Button("创建空私库") { askCreate = true }
                    .buttonStyle(.borderedProminent).disabled(name.isEmpty || taken)
            } else {
                if repos.isEmpty {
                    Text("当前账号还没有可用的私库，请核对使用的 GitHub 账号。").foregroundStyle(.secondary)
                } else {
                    if repos.count > 8 {
                        TextField("按仓库名筛选", text: $form.filter).textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Picker("已有私库", selection: $form.chosen) {
                            Text("选择仓库").tag("")
                            ForEach(repos.filter { form.filter.isEmpty || $0.localizedCaseInsensitiveContains(form.filter) || $0 == form.chosen }, id: \.self) {
                                Text($0).tag($0)
                            }
                        }
                        if !form.isJoining {
                            Button("新建私库…") { form.creating = true }
                        }
                    }
                }
                if form.isJoining {
                    Text("在下方获取本机配对码，请主设备批准。再粘贴主设备的公开配对码。")
                        .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                    TextField("主设备的公开配对码", text: $form.owner).textFieldStyle(.roundedBorder)
                } else {
                    Text("连接时只核对仓库。保存范围并确认上传后才会写入首个快照。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button(form.isJoining ? "核对设备并读取云端目录" : "连接空私库") {
                    let code = form.owner.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.run(["init", form.chosen] + scope + (form.isJoining ? ["--owner", code] : []),
                              success: "设备已连接。保存范围后可预览传输。")
                }.buttonStyle(.borderedProminent)
                    .disabled(!repos.contains(form.chosen) || (form.isJoining && form.owner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || model.dirty)
                if model.dirty { Text("请先回到「同步范围」保存或取消修改。").foregroundStyle(warningInk) }
            }
        }
        .alert("新建 GitHub 私有仓库？", isPresented: $askCreate) {
            Button("取消", role: .cancel) {}
            Button("创建空私库") {
                model.run(["create-private", "--confirm-name", name] + scope, success: "已创建空私库，请确认后连接。")
            }
        } message: { Text(session.github.login + "/" + name + "\n只创建空仓库，尚未上传任何配置。") }
        .onChange(of: form.isJoining) { _, _ in form.creating = false }
        .disabled(model.busy)
        .onChange(of: session.github.id, initial: true) { _, _ in form.connect(session) }
        .onChange(of: repos) { _, _ in form.connect(session) }
        .onChange(of: session.created) { _, value in
            if let value { form.chosen = value; form.creating = false; form.filter = "" }
        }
    }

    private func deviceOption(joining: Bool) -> some View {
        let selected = model.setup.isJoining == joining
        let title = joining ? "另一台 Mac" : "第一台 Mac"
        return Button { model.setup.isJoining = joining } label: {
            HStack(spacing: 10) {
                Image(systemName: joining ? "icloud.and.arrow.down" : "icloud.and.arrow.up")
                    .font(.title2).foregroundStyle(selected ? style.accent : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).fontWeight(.medium)
                    Text(joining ? "从已有快照恢复" : "连接空私库").foregroundStyle(.secondary).font(.callout)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? style.accent : .secondary)
            }.padding(12).frame(maxWidth: .infinity).contentShape(Rectangle())
                .background(selected ? style.selection : .clear, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? style.accent : style.outline,
                                                                          lineWidth: selected ? 1.5 : 1))
        }.buttonStyle(RelayButtonStyle(highlight: true))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static func suggested(in repos: [String], owner: String) -> String {
        let expected = (owner + "/" + defaultRepository).lowercased()
        return repos.first { $0.lowercased() == expected } ?? ""
    }
}

/// Keep unfinished setup in memory across sidebar navigation, never in a
/// preferences file. A different account must start with a fresh pairing draft.
@MainActor @Observable final class SetupDraft {
    private var account: Int64?
    var chosen = ""
    var newName = GitHubSetup.defaultRepository
    var owner = ""
    var isJoining = false
    var creating = false
    var filter = ""

    func connect(_ session: GitHubList) {
        let repos = session.repositories ?? []
        let suggested = GitHubSetup.suggested(in: repos, owner: session.github.login)
        if account != session.github.id {
            account = session.github.id
            owner = ""
            newName = GitHubSetup.defaultRepository
            isJoining = false
            creating = false
            filter = ""
            chosen = session.created ?? suggested
        } else if !repos.contains(chosen) {
            chosen = suggested
        }
    }
}
