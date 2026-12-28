import SwiftUI

enum Direction: String, CaseIterable, Identifiable, Codable {
    case upload, download
    var id: String { rawValue }
    var title: String { self == .upload ? "上传" : "下载" }
    var scopeLabel: String { self == .upload ? "上传到云端" : "下载到本机" }
    var subtitle: String { self == .upload ? "本机 → 云端" : "云端 → 本机" }
    var symbol: String { self == .upload ? "arrow.up.circle" : "arrow.down.circle" }
    var cmd: String { self == .upload ? "preview" : "download-preview" }
}

struct AppVersion: Codable, Identifiable {
    let key, title, local, remote, state, account: String
    var id: String { key }
    var result: String {
        ["equal":"版本一致","newer":"本机较新","missing":"需要安装","upgrade":"需要升级",
         "different":"版本不同","unknown":"版本待核对"][state] ?? "待核对"
    }
    var identity: String {
        ["match":"账号一致","mismatch":"账号不一致","manual":"需在应用内核对账号",
         "signed_in":"已登录，账号待核对","included":"已包含账号核对摘要",
         "unrecorded":"云端没有可核对的账号摘要","unknown":"登录状态待检查"][account] ?? ""
    }
    var installable: Bool {
        (["claude","gemini","codex"].contains(key) || key.hasPrefix("package:formula/") || key.hasPrefix("package:cask/"))
        && ["upgrade","missing"].contains(state)
        && !remote.isEmpty && remote != "unknown"
    }
    var source: URL? {
        let sites = ["claude-desktop":"https://claude.com/download",
                     "codex-desktop":"https://openai.com/codex/",
                     "peaceclaude":"https://github.com/ai-tricky-monkey/PeaceClaude/releases",
                     "gemini":"https://geminicli.com/docs/get-started/installation/",
                     "codex":"https://developers.openai.com/codex/cli/",
                     "claude":"https://code.claude.com/docs/en/setup"]
        guard let site = sites[key] else { return nil }
        return URL(string: site)
    }
}

struct CheckedFile: Codable, Identifiable {
    let path, state: String
    var id: String { path }
}

struct FileCheck: Codable, Identifiable {
    let group: String
    let total, matched: Int
    let items: [CheckedFile]
    var id: String { group }
    var passed: Bool { total > 0 && matched == total }
    var missing: Int { items.filter { $0.state == "missing" }.count }
    var excluded: Int { items.filter { $0.state == "excluded" }.count }
    var title: String {
        ["codex":"Codex","claude":"Claude","gemini":"Gemini","peaceclaude":"PeaceClaude",
         "accounts":"云账号","tools":"软件清单","shell":"Shell","agents":"共享规则"][group]
         ?? group.replacingOccurrences(of: "settings:", with: "软件配置 · ")
    }
}

struct Verification: Decodable {
    let direction: Direction
    let revision: String
    let checks: [FileCheck]
    let applications: [AppVersion]
    let discrepancies: [String]
    let complete: Bool
}

struct FilePreview: Decodable {
    let path, content: String
    let truncated: Bool
}

struct GitHubUser: Decodable {
    let login: String
    let id: Int64
}

struct GitHubList: Decodable {
    let github: GitHubUser
    let source: String
    var repositories: [String]?
    var created: String?
}

struct TransferStage {
    let direction: Direction
    var completed: Int
    var title: String
    var total = 3
}

func readablePath(_ path: String) -> String {
    path.hasPrefix("package:") ? "软件 · " + String(path.dropFirst(8)) : path
}
