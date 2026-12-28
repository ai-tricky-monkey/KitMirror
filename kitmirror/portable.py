"""Per-application adapters. Never copy a PeaceClaude device or network identity."""
import json
import re
from .common import Problem, home_path, require

PEACE = ".peaceclaude/config.json"
PROFILE_FILE = re.compile(r"^\.peaceclaude/profiles/[A-Za-z0-9][A-Za-z0-9_.-]{0,99}/claude-config/(?:settings\.json|CLAUDE\.md|keybindings\.json|mcp\.json)$")
PROFILE_FILES = ("settings.json", "CLAUDE.md", "keybindings.json", "mcp.json")
APPEARANCE = {"theme_mode", "preset_light", "preset_dark", "surface_texture", "ui_font", "code_font",
              "ui_font_size", "code_font_size"}
# Only simple values from documented portable preferences survive projection.
PEACE_KEYS = {"appearance": APPEARANCE, "identity": {"language", "locale"}}
CONFIG = re.compile(r"^\.config/([a-zA-Z0-9][a-zA-Z0-9._+-]{0,68})/(?:config|settings)\.(?:json|toml|conf|ya?ml|ini)$")
EXCLUDED = {"kitmirror", "peacerelay", "gh", "glab", "gcloud", "aws", "azure", "aliyun", "rclone", "ssh",
            "keyrings", "docker", "git", "kube", "peaceclaude", "pass", "op", "1password", "vault"}
BUNDLE_GROUPS = {"claude": "claude", "claude-code": "claude", "codex": "codex",
                 "codex-app": "codex", "gemini-cli": "gemini", "peaceclaude": "peaceclaude"}


def settings_group(path):
    m = CONFIG.fullmatch(path)
    if m and m[1].lower() not in EXCLUDED:
        return "settings:" + m[1]
    return None


def settings_key(title):
    return settings_group(".config/" + title + "/config.json")


def settings_paths(home, title):
    if not settings_key(title):
        return []
    folder = home_path(home, ".config/" + title)
    if not folder.is_dir() or folder.is_symlink():
        return []
    return [str(x.relative_to(home)) for x in folder.iterdir()
            if x.is_file() and not x.is_symlink() and CONFIG.fullmatch(str(x.relative_to(home)))]


def peace_paths(home):
    folder = home_path(home, ".peaceclaude/profiles")
    if not folder.is_dir() or folder.is_symlink():
        return []
    files = []
    for child in folder.iterdir():
        source = child / "claude-config"
        if child.is_symlink() or not child.is_dir() or source.is_symlink() or not source.is_dir():
            continue
        for file in PROFILE_FILES:
            path = source / file
            rel = str(path.relative_to(home))
            if PROFILE_FILE.fullmatch(rel) and not path.is_symlink() and path.is_file():
                files.append(rel)
    return files


def project_peace(text):
    try:
        raw = json.loads(text)
    except (TypeError, ValueError):
        raise Problem("PeaceClaude 设置格式无效") from None
    require(isinstance(raw, dict), "PeaceClaude 配置无效")
    result = {}
    for section, keys in PEACE_KEYS.items():
        values = raw.get(section, {})
        require(isinstance(values, dict), "PeaceClaude 偏好格式无效")
        kept = {k: v for k, v in values.items() if k in keys and
                ((type(v) is int and 0 <= v <= 512) or
                 (isinstance(v, str) and len(v) < 160 and not any(ord(c) < 32 for c in v)))}
        if kept:
            result[section] = kept
    return result


def replace_peace(current, text):
    fields = project_peace(text)
    require(fields == json.loads(text), "远端包含不可迁移的 PeaceClaude 设置")
    try:
        base = json.loads(current or "{}")
    except ValueError:
        raise Problem("保留本机文件，无法解析现有 PeaceClaude 配置") from None
    require(isinstance(base, dict), "PeaceClaude 本机配置无效")
    for section, keys in PEACE_KEYS.items():
        values = base.get(section, {})
        require(isinstance(values, dict), "PeaceClaude 本机偏好无效")
        for key in keys:
            values.pop(key, None)
        values.update(fields.get(section, {}))
        if values or section in base:
            base[section] = values
    return (json.dumps(base, indent=2, ensure_ascii=False) + "\n").encode()
