"""Local, independent upload and download policies. Never part of the vault."""
import json
from .catalog import FIXED, group, valid_selection
from .common import Problem, pack, require
from .tools import NAME
from .portable import BUNDLE_GROUPS, PROFILE_FILE, settings_key

KINDS = ("formula", "cask", "codex", "claude", "gemini")
BY_FILE = {p: k for k, names in FIXED.items() if k != "tools" for p in names}


def package_id(kind, name):
    require(kind in KINDS and isinstance(name, str), "软件清单类型无效")
    parts = name.split("/")
    require(len(parts) == (2 if kind in ("codex", "claude") else 1)
            and all(NAME.fullmatch(p) for p in parts), "软件清单名称无效")
    return "package:" + kind + "/" + name


def validate_scope(values):
    require(isinstance(values, (tuple, list, set)) and len(values) <= 30000, "范围无效或过大")
    for key in values:
        require(isinstance(key, str), "无效同步范围")
        if key.startswith("package:"):
            kind, _, name = key[8:].partition("/")
            package_id(kind, name)
        elif key.startswith("file:"):
            require(key[5:] in BY_FILE or PROFILE_FILE.fullmatch(key[5:]), "文件不在允许列表中")
        else:
            require(valid_selection(key), "选择包含不支持的项目")
    result = set(values)
    for key in values:
        if key.startswith(("package:formula/", "package:cask/")):
            app = BUNDLE_GROUPS.get(key.split("/", 1)[1])
            if app and not any(k.startswith("file:") and group(k[5:]) == app for k in values):
                result.add(app)
    return sorted(result)


def includes(scope, path):
    return group(path) in scope or "file:" + path in scope


def software_selected(scope):
    return any(k == "tools" or k.startswith("package:") for k in scope)


def names(data):
    require(isinstance(data, dict) and set(data) <= set(KINDS), "未知软件清单格式")
    result = set()
    for kind, items in data.items():
        require(isinstance(items, list), "软件清单格式不正确")
        result.update(package_id(kind, item) for item in items)
    return result


def manifest(item, home):
    if item is None:
        return set()
    try:
        return names(json.loads(str(home).join(item["parts"])))
    except (ValueError, TypeError, KeyError):
        raise Problem("软件清单解析失败，请先检查清单") from None


def merged_manifest(values):
    data = {k: [] for k in KINDS}
    for key in sorted(values):
        kind, _, name = key[8:].partition("/")
        data[kind].append(name)
    return {"parts": [pack(data).decode()], "exec": False}


def selected_names(values, scope):
    return values if "tools" in scope else values.intersection(scope)


def details(cfg):
    upload = cfg.get("upload", cfg.get("selected", []))
    download = cfg.get("download", cfg.get("selected", []))
    return dict(upload=upload, download=download, selected=sorted(set(upload) | set(download)))


def expanded(scope):
    result = set(scope)
    for key in scope:
        if key.startswith(("package:formula/", "package:cask/")):
            app = key.split("/", 1)[1]
            setting = None if app in BUNDLE_GROUPS else settings_key(app)
            if setting:
                result.add(setting)
    return result
