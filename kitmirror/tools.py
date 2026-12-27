"""Portable software inventories. Only reviewed Homebrew names are executable."""
import json
import re
import shutil

from .common import atomic, cli_environment, home_path, pack, read_json, require, run

INVENTORY = ".config/kitmirror/tools.json"
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9@+._-]{0,100}")


def inventory(home, preview=False):
    formulas, casks = [], []
    if shutil.which("brew"):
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
    if preview:
        return result
    path = home_path(home, INVENTORY)
    require(not path.is_symlink(), "软件清单不能是链接")
    atomic(path, pack(result))
    return {key: len(values) for key, values in result.items()}


def packages(home, kind=None, name=None):
    path = home_path(home, INVENTORY)
    require(path.is_file() and not path.is_symlink(), "请先生成或拉取软件清单")
    desired = read_json(path)
    if kind:
        require(kind in ("formula", "cask", "codex", "claude") and isinstance(desired.get(kind), list)
                and name in desired[kind], "只能安装清单中的软件")
        if kind in ("formula", "cask"):
            require(NAME.fullmatch(name), "软件名称不符合要求")
            cmd = ["brew", "install", "--" + kind, name]
        else:
            parts = name.split("/")
            require(len(parts) == 2 and all(NAME.fullmatch(p) and "@" not in p for p in parts),
                    "只接受已配置市场中的插件名")
            cmd = [kind, "plugin", "add" if kind == "codex" else "install", parts[1] + "@" + parts[0]]
        env = cli_environment(home) if kind in ("codex", "claude") else None
        run(cmd, env=env, timeout=900, reason="安装未完成，请检查 CLI、插件市场与授权设置")
        return {"installed": name}
    return desired
