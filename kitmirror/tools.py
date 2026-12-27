"""Portable software inventories. Only reviewed Homebrew names are executable."""
import json
import re
from pathlib import Path

from .common import atomic, home_path, pack, read_json, require, run

INVENTORY = ".config/kitmirror/tools.json"
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9@+._-]{0,100}")


def inventory(home):
    formulas = run(["brew", "leaves"]).decode().splitlines()
    casks = run(["brew", "list", "--cask", "-1"]).decode().splitlines()
    result = {"formula": sorted(x for x in formulas if NAME.fullmatch(x)),
              "cask": sorted(x for x in casks if NAME.fullmatch(x))}
    for name, folder, pattern in (("gemini", ".gemini/extensions", "*"),
                                  ("codex", ".codex/plugins/cache", "*/*"),
                                  ("claude", ".claude/plugins/cache", "*/*")):
        root = home_path(home, folder)
        result[name] = sorted(str(p.relative_to(root)) for p in root.glob(pattern)
                              if p.is_dir() and all(NAME.fullmatch(v) for v in p.relative_to(root).parts))
    path = home_path(home, INVENTORY)
    require(not path.is_symlink(), "软件清单不能是链接")
    atomic(path, pack(result))
    return {key: len(values) for key, values in result.items()}


def packages(home, kind=None, name=None):
    path = home_path(home, INVENTORY)
    require(path.is_file() and not path.is_symlink(), "请先生成或拉取软件清单")
    desired = read_json(path)
    if kind:
        require(kind in ("formula", "cask") and NAME.fullmatch(name) and name in desired[kind],
                "仅能安装清单里指定的 Homebrew 公式或应用")
        run(["brew", "install", "--" + kind, name], timeout=900)
        return {"installed": name}
    return desired
