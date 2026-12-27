import SwiftUI

struct Prerequisites: View {
    @EnvironmentObject private var model: Model
    @State private var missing: [String] = []
    @State private var installing = false
    @State private var ask = false
    @State private var hasBrew = false
    @State private var hasDeveloperTools = true
    private func brewPath() -> String? {
        ["/opt/homebrew/bin/brew","/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func check() {
        hasBrew = brewPath() != nil
        let dirs = ["/opt/homebrew/bin/", "/usr/local/bin/", NSHomeDirectory() + "/.local/bin/"]
        missing = ["gh", "age"].filter { name in
            !dirs.contains(where: { FileManager.default.isExecutableFile(atPath: $0 + name) })
        }
        hasDeveloperTools = FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git") ||
            FileManager.default.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !hasDeveloperTools || !missing.isEmpty {
                Panel {
                    Label("这台 Mac 还需要准备", systemImage: "wrench.and.screwdriver").font(.headline)
                    if !hasDeveloperTools {
                        Text("同步引擎需要 Apple 命令行工具中的 Git 与 Python 3。在终端执行下方命令后，按系统提示安装。")
                        Text("xcode-select --install").font(.body.monospaced()).textSelection(.enabled)
                    }
                    if !missing.isEmpty {
                        Text("需要 GitHub CLI 与 age 1.3 以上。未检测到 " + missing.joined(separator: "、"))
                        if hasBrew {
                            Button("通过 Homebrew 安装缺失工具") { ask = true }
                                .disabled(installing || !hasDeveloperTools)
                        } else {
                            HStack {
                                Link("下载 GitHub CLI", destination: URL(string: "https://cli.github.com/")!)
                                Link("下载 age", destination: URL(string: "https://github.com/FiloSottile/age/releases")!)
                                Link("了解 Homebrew", destination: URL(string: "https://brew.sh/")!)
                            }
                        }
                    }
                    if installing { ProgressView().controlSize(.small) }
                    Button("重新检测") { check(); model.run(["status"]) }.disabled(installing)
                }
            }
        }.onAppear { check() }
        .alert("安装缺失的命令行工具？", isPresented: $ask) {
            Button("取消", role: .cancel) {}
            Button("确认安装") { install() }
        } message: { Text("使用已安装的 Homebrew 下载并安装 " + missing.joined(separator: "、") + " 及其依赖。") }
    }

    private func install() {
        guard let path = brewPath(), !missing.isEmpty else { return }
        let packages = missing
        installing = true
        Task {
            let result = await Task.detached {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = ["install"] + packages
                p.standardInput = FileHandle.nullDevice
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
            }.value
            installing = false
            check()
            if result { model.run(["status"], success: "工具安装已完成") }
            else { model.error = "安装未完成，请在终端检查 Homebrew 后重新检测。" }
        }
    }
}
