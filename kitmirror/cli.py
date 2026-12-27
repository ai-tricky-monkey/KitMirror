"""KitMirror CLI and local JSON interface used by the native client."""
import argparse
import json
import os
import sys
from pathlib import Path

from . import VERSION
from .catalog import paths
from .common import Problem, exclusive, require, state_root
from .engine import Engine
from .tools import inventory, packages


def parser():
    p = argparse.ArgumentParser(prog="kitmirror")
    p.add_argument("--version", action="version", version="KitMirror " + VERSION)
    cmds = p.add_subparsers(dest="command", required=True)
    for action in ("identity", "status", "catalog", "plan", "pull", "preview", "inventory", "inventory-preview", "packages"):
        cmds.add_parser(action)
    connect = cmds.add_parser("init")
    connect.add_argument("repo", help="GitHub owner/private-repository")
    connect.add_argument("--owner", help="public pairing card from the first Mac")
    cmds.add_parser("inspect").add_argument("groups", nargs="*")
    cmds.add_parser("select").add_argument("groups", nargs="*")
    cmds.add_parser("interval").add_argument("minutes", type=int)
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
    if c == "identity":
        return e.identity()
    if c in ("status", "catalog"):
        return e.status() if c == "status" else e.status()["catalog"]
    if c == "init":
        return e.init(a.repo, a.owner)
    if c == "inspect":
        return {"paths": paths(e.home, a.groups)}
    if c in ("inventory", "inventory-preview"):
        return inventory(e.home, preview=c == "inventory-preview")
    if c == "packages":
        return packages(e.home)
    if c == "install":
        return packages(e.home, a.kind, a.name)
    require(e.cfg, "请先连接私有配置仓库")
    if c == "select":
        return e.configure(groups=a.groups)
    if c == "interval":
        return e.configure(interval=a.minutes)
    if c == "events":
        return e.configure(events=a.mode == "on")
    if c == "pair":
        return e.member(add=a.card)
    if c == "revoke":
        return e.member(remove=a.device)
    if c in ("plan", "pull"):
        return e.pull(dry=c == "plan")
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
