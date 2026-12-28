"""PeaceRelay CLI and local JSON interface used by the native client."""
import argparse
import json
import os
import sys

from pathlib import Path

from . import github, software
from .review import preview_file
from .scope import expanded, includes, validate_scope, selected_names

from . import VERSION
from .catalog import paths
from .common import Problem, exclusive, require, state_root
from .engine import Engine
from .tools import inventory, packages, preview_stages


def parser():
    p = argparse.ArgumentParser(prog="peacerelay")
    p.add_argument("--version", action="version", version="PeaceRelay " + VERSION)
    cmds = p.add_subparsers(dest="command", required=True)
    for action in ("identity", "status", "catalog", "plan", "download-preview", "preview", "inventory", "packages"):
        cmds.add_parser(action)
    inspect_software = cmds.add_parser("inventory-preview", help="仅在本机预览软件与插件，不保存")
    preview_mode = inspect_software.add_mutually_exclusive_group()
    preview_mode.add_argument("--versions", action="store_true", help="同时读取已适配的桌面应用与 CLI 版本")
    preview_mode.add_argument("--stream", action="store_true", help="按来源逐行输出本机软件和版本，只读且不占用同步锁")
    cmds.add_parser("login", help="通过 GitHub CLI 在浏览器中登录 PeaceRelay")
    show = cmds.add_parser("review-file", help="仅在本机按需查看脱敏正文")
    show.add_argument("path")
    show.add_argument("--remote", action="store_true")
    connect = cmds.add_parser("init")
    connect.add_argument("repo", help="GitHub owner/private-repository")
    connect.add_argument("--owner", help="public pairing card from the first Mac")
    repos = cmds.add_parser("repositories", help="列出当前 GitHub 账号可用的私有仓库")
    create = cmds.add_parser("create-private", help="在指定 GitHub 账号下创建空私库，不上传配置")
    for command in (connect, repos, create):
        command.add_argument("--source", choices=("cli", "app"), default="cli")
    connect.add_argument("--account", type=int)
    create.add_argument("--account", type=int, required=True)
    create.add_argument("--confirm-name", required=True)
    cmds.add_parser("pull").add_argument("--confirm", metavar="PREVIEW_ID")
    inspect = cmds.add_parser("inspect")
    inspect.add_argument("--remote", action="store_true", help="仅预览上次比较缓存的云端路径")
    inspect.add_argument("groups", nargs="*")
    scope = cmds.add_parser("scope", help="分别保存本机上传和下载范围。省略的方向保持原选择")
    scope.add_argument("--upload", nargs="*")
    scope.add_argument("--download", nargs="*")
    cmds.add_parser("select").add_argument("groups", nargs="*")
    cmds.add_parser("interval").add_argument("minutes", type=int)
    cmds.add_parser("verify").add_argument("direction", choices=("upload", "download"))
    cmds.add_parser("account-check").add_argument("mode", choices=("on", "off"))
    exact = cmds.add_parser("install-version")
    exact.add_argument("key")
    exact.add_argument("--confirm-version", required=True)
    cmds.add_parser("events").add_argument("mode", choices=["on", "off"])
    cmds.add_parser("pair").add_argument("card")
    cmds.add_parser("revoke").add_argument("device")
    cmds.add_parser("push").add_argument("--confirm", required=True, metavar="PREVIEW_ID")
    resolve = cmds.add_parser("resolve")
    resolve.add_argument("id")
    resolve.add_argument("choice", choices=["cloud", "local", "skip", "exclude", "delete"])
    cmds.add_parser("restore").add_argument("--confirm", required=True, choices=["last"])
    add = cmds.add_parser("install")
    add.add_argument("kind", choices=["formula", "cask", "codex", "claude"])
    add.add_argument("name")
    return p


def dispatch(e, a):
    c = a.command
    if c == "login":
        require(not e.cfg, "已关联仓库，请使用原 GitHub 账号")
        env = github.environment(e.root, "app")
        env.pop("GH_PROMPT_DISABLED", None)
        env["NO_COLOR"] = "1"
        os.execvpe("gh", ["gh", "auth", "login", "--web", "--hostname", "github.com",
                           "--git-protocol", "https", "--skip-ssh-key"], env)
    if c == "review-file":
        return preview_file(e, a.path, a.remote)
    if c == "identity":
        return e.identity()
    if c in ("status", "catalog"):
        return e.status() if c == "status" else e.status()["catalog"]
    if c == "init":
        return e.init(a.repo, a.owner, source=a.source, uid=a.account)
    if c == "repositories":
        return github.repositories(e.root, a.source)
    if c == "create-private":
        require(not e.cfg, "当前设备已连接，不创建新仓库")
        return github.create(e.root, a.source, a.account, a.confirm_name)
    if c == "inspect":
        groups = expanded(validate_scope(a.groups))
        if a.remote:
            cached = e.cfg or {}
            rows = [p for p in cached.get("remote_files", []) if includes(groups, p)]
            packages_ = selected_names(set(cached.get("remote_software", [])), groups)
        else:
            rows = paths(e.home, [g for g in groups if not g.startswith("package:")])
            packages_ = {g for g in groups if g.startswith("package:")}
        return {"paths": sorted(rows + list(packages_))}
    if c == "scope":
        require(a.upload is not None or a.download is not None, "请指定上传或下载范围")
        return e.configure(upload=a.upload, download=a.download)
    if c == "inventory-preview" and a.versions:
        return {"packages": inventory(e.home, preview=True),
                "versions": software.probes(e.home, set(software.PROVIDERS))}
    if c in ("inventory", "inventory-preview"):
        return inventory(e.home, preview=c == "inventory-preview")
    if c == "packages":
        return packages(e.home)
    if c == "install":
        if a.kind in ("formula", "cask") and e.cfg:
            key = "package:" + a.kind + "/" + a.name
            require(key not in e.cfg.get("remote_software", []),
                    "云端清单中的软件需先核验下载范围，再用 install-version 确认指定版本")
        return packages(e.home, a.kind, a.name)
    require(e.cfg, "请先连接私有配置仓库")
    if c == "select":
        return e.configure(groups=a.groups)
    if c == "interval":
        return e.configure(interval=a.minutes)
    if c == "verify":
        return e.verify(a.direction)
    if c == "account-check":
        return e.configure(accounts=a.mode == "on")
    if c == "install-version":
        return e.install_version(a.key, a.confirm_version)
    if c == "events":
        return e.configure(events=a.mode == "on")
    if c == "pair":
        return e.member(add=a.card)
    if c == "revoke":
        return e.member(remove=a.device)
    if c in ("plan", "pull", "download-preview"):
        return e.pull(dry=c == "plan", preview=c == "download-preview",
                      confirmation=getattr(a, "confirm", None))
    if c == "resolve":
        return e.resolve(a.id, a.choice)
    if c == "restore":
        return e.restore()
    if c in ("preview", "push"):
        return e.publish(getattr(a, "confirm", None))
    raise Problem("未知命令")


def main():
    os.umask(0o077)
    args = parser().parse_args()
    try:
        home = Path.home().resolve()
        if args.command == "inventory-preview" and args.stream:
            for stage in preview_stages(home):
                print(json.dumps(stage, ensure_ascii=False), flush=True)
            return
        root = state_root(home)
        with exclusive(root):
            out = dispatch(Engine(home, root), args)
        print(json.dumps(out, ensure_ascii=False))
    except Problem as exc:
        print(json.dumps({"error": str(exc)}, ensure_ascii=False))
        sys.exit(1)
    except Exception as exc:
        # Never echo parser exceptions, environment or a remote path in diagnostics.
        print(json.dumps({"error": "配置无效或文件访问失败", "type": type(exc).__name__},
                         ensure_ascii=False))
        sys.exit(1)
