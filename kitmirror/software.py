"""Version and identity probes. No executable path or command comes from a snapshot."""
import os
import json
import re
import plistlib
import shutil
from pathlib import Path

from .catalog import group
from .common import Problem, digest, require, run
from .portable import settings_key
from .scope import package_id

CLI = {"claude": "@anthropic-ai/claude-code", "codex": "@openai/codex", "gemini": "@google/gemini-cli"}
DESKTOP = {
    "claude-desktop": ("claude", "com.anthropic.claudefordesktop", ["Claude"]),
    "codex-desktop": ("codex", "com.openai.codex", ["Codex", "ChatGPT"]),
    "peaceclaude": ("peaceclaude", "com.peaceclaude.launcher.app", ["PeaceClaude"]),
}
TITLES = {"claude": "Claude Code", "codex": "Codex CLI", "gemini": "Gemini CLI",
          "claude-desktop": "Claude 桌面端", "codex-desktop": "Codex 桌面端", "peaceclaude": "PeaceClaude"}
VERSION = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9._,+~-]{0,79}")
EXACT = re.compile(r"\d+\.\d+\.\d+(?:-[a-zA-Z0-9.-]+)?")
PROVIDERS = ("claude", "codex", "gemini", "peaceclaude")


def owner(key):
    if key in DESKTOP:
        return DESKTOP[key][0]
    if key.startswith("package:"):
        return settings_key(key.split("/", 1)[-1]) or ""
    return key


def groups(scope):
    return {group(key[5:]) if key.startswith("file:") else key for key in scope}


def selected_apps(scope):
    keys = groups(scope)
    return {app for app in TITLES if owner(app) in keys}


def safe_version(value):
    return value if isinstance(value, str) and VERSION.fullmatch(value) else ""


def path_env(home):
    env = dict(os.environ)
    nvm = home / ".nvm/versions/node"
    paths = [str(home / ".local/bin"), str(home / ".agents/bin")]
    if nvm.is_dir():
        paths.extend(str(p / "bin") for p in sorted(nvm.glob("v*"), reverse=True) if (p / "bin").is_dir())
    env["PATH"] = env.get("PATH", "") + os.pathsep + os.pathsep.join(paths)
    env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
    return env


def desktop_version(home, key, roots=None):
    _, expected, apps = DESKTOP[key]
    for folder in roots if roots is not None else [home / "Applications", Path("/Applications")]:
        for name in apps:
            try:
                with (folder / (name + ".app") / "Contents/Info.plist").open("rb") as stream:
                    plist = plistlib.load(stream)
                if plist.get("CFBundleIdentifier") == expected:
                    return safe_version(plist.get("CFBundleShortVersionString")) or "unknown"
            except (OSError, ValueError, plistlib.InvalidFileException):
                continue
    return ""


def cli_version(home, key):
    env = path_env(home)
    command = shutil.which(key, path=env["PATH"])
    if not command:
        return ""
    try:
        result = run([command, "--version"], env=env, timeout=12).decode(errors="replace")
        match = re.search(r"(?<![.\d])(\d+\.\d+\.\d+(?:-[a-zA-Z0-9.-]+)?)\b", result[:1024])
        return safe_version(match[1]) if match else "unknown"
    except Problem:
        return "unknown"


def brew_versions(home):
    versions = {}
    env = path_env(home)
    for flag in ("formula", "cask"):
        try:
            lines = run(["brew", "list", "--" + flag, "--versions"], env=env, timeout=45)
            for line in lines.decode(errors="replace").splitlines():
                words = line.split()
                if len(words) > 1:
                    try:
                        versions[package_id(flag, words[0])] = safe_version(words[-1]) or "unknown"
                    except Problem:
                        continue
        except Problem:
            continue
    return versions


def plugin_versions(home, wanted):
    result = {}
    roots = {"gemini": ".gemini/extensions", "codex": ".codex/plugins/cache", "claude": ".claude/plugins/cache"}
    for key in wanted:
        kind, _, name = key[8:].partition("/")
        if kind not in roots:
            continue
        package_id(kind, name)
        folder = home / roots[kind] / name
        if folder.is_symlink() or not folder.is_dir():
            continue
        if kind == "gemini":
            manifest = folder / "gemini-extension.json"
            try:
                if manifest.is_file() and not manifest.is_symlink() and manifest.stat().st_size < 128 * 1024:
                    v = json.loads(manifest.read_bytes()).get("version")
                    result[key] = safe_version(v) or "unknown"
            except (OSError, ValueError, AttributeError):
                pass
        else:
            versions = [p.name for p in folder.iterdir() if not p.is_symlink() and p.is_dir() and EXACT.fullmatch(p.name)]
            if versions:
                result[key] = sorted(versions, key=lambda x: tuple(int(v) for v in x.split("-")[0].split(".")))[-1]
        result.setdefault(key, "unknown")
    return result


def probes(home, scope, offline=False):
    if offline:
        return {}
    versions = {}
    for key in sorted(selected_apps(scope)):
        v = desktop_version(home, key) if key in DESKTOP else cli_version(home, key)
        if v:
            versions[key] = v
    wanted = [k for k in scope if k.startswith(("package:formula/", "package:cask/"))]
    if wanted:
        found = brew_versions(home)
        versions.update({k: found[k] for k in wanted if k in found})
    versions.update(plugin_versions(home, [k for k in scope if k.startswith("package:")]))
    return versions


def login_info(home, key, salt):
    # Return a vault-bound comparison value only. Never persist CLI output or login material.
    env = path_env(home)
    identity = ""
    try:
        if key == "claude":
            data = json.loads(run(["claude", "auth", "status"], env=env, timeout=12))
            if not data.get("loggedIn"):
                return "unknown", ""
            identity = data.get("email") or data.get("accountId") or ""
        elif key == "peaceclaude":
            items = json.loads(run(["peaceclaude", "profile", "list", "--json"], env=env, timeout=12))
            active = next((p for p in items if p.get("active")), None)
            if not active or not active.get("has_desktop_auth"):
                return "unknown", ""
            info = active.get("account", {})
            identity = info.get("account_uuid") or info.get("email") or ""
        elif key == "codex":
            run(["codex", "login", "status"], env=env, timeout=12)
        else:
            return "manual", ""
    except (Problem, TypeError, ValueError, AttributeError):
        return "unknown", ""
    if not isinstance(identity, str) or not identity.strip():
        return "signed_in", ""
    return "signed_in", digest([salt, key, identity.strip().casefold()])


def validate_environment(doc):
    versions, accounts = doc.get("versions", {}), doc.get("account_checks", {})
    require(isinstance(versions, dict) and len(versions) <= 10000, "版本元数据无效")
    for key, value in versions.items():
        require(bool(safe_version(value)), "软件版本无效")
        if key not in TITLES:
            require(key.startswith("package:"), "软件来源无效")
            kind, _, name = key[8:].partition("/")
            package_id(kind, name)
    require(isinstance(accounts, dict) and all(k in ("claude", "peaceclaude") and
            isinstance(v, str) and re.fullmatch("[a-f0-9]{64}", v) for k, v in accounts.items()),
            "账号核对信息无效")


def compare_versions(local, target):
    if not local:
        return "missing"
    if not target or "unknown" in (local, target):
        return "unknown"
    if local == target:
        return "equal"
    if re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,5}", local) and re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,5}", target):
        return "upgrade" if tuple(map(int, local.split("."))) < tuple(map(int, target.split("."))) else "newer"
    return "different"


def brew_install(home, key, version):
    require(key.startswith(("package:formula/", "package:cask/")) and safe_version(version)
            and version != "unknown", "请选择已确认版本的 Homebrew 软件")
    kind, _, name = key[8:].partition("/")
    package_id(kind, name)
    env = path_env(home)
    current = brew_versions(home).get(key, "")
    require(compare_versions(current, version) in ("missing", "upgrade"), "不降级或覆盖现有版本")
    try:
        info = json.loads(run(["brew", "info", "--json=v2", "--" + kind, name], env=env, timeout=90))
        offered = (info["formulae"][0]["versions"]["stable"] if kind == "formula" else info["casks"][0]["version"])
    except (ValueError, KeyError, TypeError, IndexError):
        raise Problem("无法核验 Homebrew 当前提供的版本") from None
    require(offered == version, "Homebrew 当前未提供目标版本，请通过原发布渠道核对")
    run(["brew", "upgrade" if current else "install", "--" + kind, name], env=env, timeout=900,
        reason="Homebrew 安装未完成，请核对权限和软件来源")
    require(brew_versions(home).get(key) == version, "实际安装版本与目标版本不符，请重新核对")
    return {"installed": key}


def install_exact(home, key, version):
    # The registry, package ID and arguments are local constants. A downloaded
    # configuration can never provide a URL, shell snippet or executable.
    if key.startswith("package:"):
        return brew_install(home, key, version)
    require(key in CLI and EXACT.fullmatch(version), "此软件需从原发布渠道安装并重新核对")
    env = path_env(home)
    before = cli_version(home, key)
    require(compare_versions(before, version) in ("missing", "upgrade"),
            "只支持安装缺失项或升级，不执行降级或覆盖未知版本")
    location = shutil.which(key, path=env["PATH"])
    if location:
        resolved = str(Path(location).resolve())
        require("/node_modules/" + CLI[key] + "/" in resolved, "当前命令由其他渠道管理，请通过原安装方式升级")
    run(["npm", "install", "--global", "--registry=https://registry.npmjs.org/",
         CLI[key] + "@" + version], env=env, timeout=900,
        reason="指定版本安装未完成，请核对 npm、版本可用性和安装权限")
    require(cli_version(home, key) == version, "实际命令版本仍不一致，请检查命令路径或安装渠道")
    return {"installed": key}
