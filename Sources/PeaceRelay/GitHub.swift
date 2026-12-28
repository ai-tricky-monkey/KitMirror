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
    @EnvironmentObject private var model: Model
    @State private var chosen = ""
    static let defaultRepository = "PeaceRelay-vault"
    @State private var newName = GitHubSetup.defaultRepository
    @State private var owner = ""
    @State private var isJoining = false
    @State private var askCreate = false
    @State private var creating = false
    @State private var filter = ""
    private let deviceURL = URL(string: "https://github.com/login/device")!

    var body: some View {
        Prerequisites()
        Panel {
            Label("1   登录 GitHub", systemImage: "person.crop.circle").font(.headline)
            if model.loggingIn {
                if model.loginCode.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("正在等待 GitHub 返回登录验证…") }
                } else {
                    Text("请只在 GitHub 的设备登录页输入下方一次性验证码。")
                    HStack {
                        Text(model.loginCode).font(.title2.monospaced()).textSelection(.enabled)
                        Link("打开 GitHub 验证页", destination: deviceURL)
                    }
                }
                Button("取消登录") { model.cancelLogin() }
            } else {
                if let user = model.github?.github {
                    Label("当前账号   @" + user.login, systemImage: "checkmark.circle.fill").foregroundStyle(mintInk)
                }
                HStack {
                    if model.github == nil {
                        Button("登录 GitHub") { model.login() }.buttonStyle(.borderedProminent)
                    } else {
                        Button("登录其他账号") { model.login() }
                    }
                    Button("使用本机 GitHub CLI 账号") {
                        model.github = nil
                        model.run(["repositories", "--source", "cli"])
                    }
                    if model.github == nil {
                        Button("恢复上次登录") { model.run(["repositories", "--source", "app"]) }
                    }
                    if let session = model.github {
                        Button("刷新列表") { model.run(["repositories", "--source", session.source]) }
                    }
                }
                Text("使用 GitHub CLI 登录。PeaceRelay 使用独立的配置目录，钥匙串不可用时 GitHub CLI 可能将凭据保存在该目录。登录不会上传配置。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let session = model.github {
            repository(session)
        }
    }

    @ViewBuilder private func repository(_ session: GitHubList) -> some View {
        let repos = session.repositories ?? []
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = ["--source", session.source, "--account", String(session.github.id)]
        let showCreate = !isJoining && (creating || repos.isEmpty)
        let taken = repos.contains { $0.lowercased() == (session.github.login + "/" + name).lowercased() }
        Panel {
            Label("2   选择私有仓库", systemImage: "lock.shield").font(.headline)
            Picker("这台 Mac", selection: $isJoining) {
                Text("第一台 Mac · 空仓库").tag(false)
                Text("另一台 Mac · 已有快照").tag(true)
            }.pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
            Divider()
            if showCreate {
                HStack {
                    Text(session.github.login + " /").foregroundStyle(.secondary)
                    TextField("新私库名称", text: $newName).textFieldStyle(.roundedBorder)
                    if !repos.isEmpty {
                        Button("使用已有私库") { creating = false }
                    }
                }
                if taken {
                    Text("已有同名仓库，可以直接选择它。").font(.callout).foregroundStyle(.orange)
                }
                Button("创建空私库") { askCreate = true }
                    .buttonStyle(.borderedProminent).disabled(name.isEmpty || taken)
            } else {
                if repos.isEmpty {
                    Text("当前账号还没有可用的私库，请核对使用的 GitHub 账号。").foregroundStyle(.secondary)
                } else {
                    if repos.count > 8 {
                        TextField("按仓库名筛选", text: $filter).textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Picker("已有私库", selection: $chosen) {
                            Text("选择仓库").tag("")
                            ForEach(repos.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) || $0 == chosen }, id: \.self) {
                                Text($0).tag($0)
                            }
                        }
                        if !isJoining {
                            Button("新建私库…") { creating = true }
                        }
                    }
                }
                if isJoining {
                    Text("在下方获取本机配对码，请主设备批准。再粘贴主设备的公开配对码。")
                        .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                    TextField("主设备的公开配对码", text: $owner).textFieldStyle(.roundedBorder)
                } else {
                    Text("连接时只核对仓库。保存范围并确认上传后才会写入首个快照。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button(isJoining ? "核对设备并读取云端目录" : "连接空私库") {
                    let code = owner.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.run(["init", chosen] + scope + (isJoining ? ["--owner", code] : []),
                              success: "设备已连接。保存范围后可预览传输。")
                }.buttonStyle(.borderedProminent)
                    .disabled(!repos.contains(chosen) || (isJoining && owner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || model.dirty)
                if model.dirty { Text("请先回到「同步范围」保存或取消修改。").foregroundStyle(.orange) }
            }
        }
        .alert("新建 GitHub 私有仓库？", isPresented: $askCreate) {
            Button("取消", role: .cancel) {}
            Button("创建空私库") {
                model.run(["create-private", "--confirm-name", name] + scope, success: "已创建空私库，请确认后连接。")
            }
        } message: { Text(session.github.login + "/" + name + "\n只创建空仓库，尚未上传任何配置。") }
        .onChange(of: isJoining) { _, _ in creating = false }
        .onChange(of: session.github.id, initial: true) { _, _ in
            owner = ""
            filter = ""
            creating = false
            chosen = session.created ?? Self.suggested(in: repos, owner: session.github.login)
        }
        .onChange(of: repos) { _, list in
            if !list.contains(chosen) { chosen = Self.suggested(in: list, owner: session.github.login) }
        }
        .onChange(of: session.created) { _, value in
            if let value { chosen = value; creating = false }
        }
    }

    static func suggested(in repos: [String], owner: String) -> String {
        let expected = (owner + "/" + defaultRepository).lowercased()
        return repos.first { $0.lowercased() == expected } ?? ""
    }
}
