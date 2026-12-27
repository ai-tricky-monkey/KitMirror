"""The allowlist is local code. No remote manifest can add a destination."""
import os
import re
import stat
import unicodedata
from pathlib import Path

from .common import MAX_ITEM, Problem, atomic, home_path, require

FIXED = {
    "codex": (".codex/config.toml", ".codex/AGENTS.md"),
    "claude": (".claude/settings.json", ".claude/CLAUDE.md",
               "Library/Application Support/Claude/claude_desktop_config.json"),
    "gemini": (".gemini/settings.json", ".gemini/GEMINI.md"),
    "agents": (".agents/mcp/mcp.json", ".agents/memory/global-rules.md"),
    "shell": (".zshrc", ".zprofile", ".zshenv", ".config/kitmirror/env.sh"),
    "accounts": (".agents/.account.yaml", ".aliyun/config.json",
                 ".tccli/default.credential", ".tccli/default.configure"),
    "tools": (".config/kitmirror/tools.json",),
}
LABELS = dict(codex="Codex", claude="Claude", gemini="Gemini", agents="MCP 和共享规则",
              shell="Shell 与环境变量", accounts="云账号与凭据", tools="软件清单")
APPS = (".agents", ".codex", ".claude", ".gemini")
EDITABLE = {".md", ".json", ".sh", ".toml", ".yaml", ".yml", ".txt", ".py", ".js",
            ".ts", ".mjs", ".zsh", ".rb", ".css", ".html", ".swift", ".go", ".rs"}
EXCLUDES = {"node_modules", "dist", "build", "vendor", "venv", "__pycache__", "target",
            "cache", "sessions", "history", "credentials", "cookies", "tokens", "auth.json",
            "credentials.json", "secrets.json", "token.json"}
SKILL_NAME = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,99}"
SKILL = re.compile(r"^(\.agents|\.codex|\.claude|\.gemini)/skills/(" + SKILL_NAME + r")(?:/(.+))?$")
PROFILE = re.compile(r"^\.config/kitmirror/profiles/(" + SKILL_NAME + r")/([^/]+\.(?:toml|json|yaml|yml|conf))$")


def group(path):
    for key, names in FIXED.items():
        if path in names:
            return key
    m = PROFILE.fullmatch(path)
    if m and not m[2].startswith("."):
        return "profile:" + m[1]
    m = SKILL.fullmatch(path)
    if m and (not m[3] or allowed_text(m[3])):
        return "skill:" + m[2]
    raise Problem("发现未允许的目标路径")


def allowed_text(rel):
    return (all(not x.startswith(".") and x.casefold() not in EXCLUDES for x in rel.split("/"))
            and Path(rel).suffix.lower() in EDITABLE)


def catalog(home):
    result = {k: {"id": k, "title": LABELS[k], "count": sum((home / p).is_file() for p in paths)}
              for k, paths in FIXED.items()}
    for app in APPS:
        root = home_path(home, app + "/skills")
        if not root.is_dir() or root.is_symlink():
            continue
        for p in root.iterdir():
            if not re.fullmatch(SKILL_NAME, p.name) or not p.is_dir():
                continue
            if p.is_symlink() and (app == ".agents" or p.resolve() != home / ".agents/skills" / p.name):
                continue
            if not (p / "SKILL.md").is_file():
                continue
            key = "skill:" + p.name
            result.setdefault(key, {"id": key, "title": p.name, "count": 0})["count"] += 1
    folder = home_path(home, ".config/kitmirror/profiles")
    if folder.is_dir() and not folder.is_symlink():
        for p in folder.iterdir():
            if p.is_dir() and not p.is_symlink() and re.fullmatch(SKILL_NAME, p.name):
                key = "profile:" + p.name
                result[key] = dict(id=key, title=p.name, count=1)
    return result


def valid_selection(key):
    return key in FIXED or re.fullmatch(r"(skill|profile):" + SKILL_NAME, key)


def portable(text, home):
    # Splitting keeps literal placeholders and other usernames intact.
    prefix = re.escape(str(home))
    return re.split(r"(?<![A-Za-z0-9_./-])" + prefix + r"(?=/|$|[\s'\"\],:;)])", text)


def read_item(home, path):
    group(path)
    p = home_path(home, path)
    m = SKILL.fullmatch(path)
    if p.is_symlink():
        require(m and not m[3] and m[1] != ".agents" and
                p.resolve() == home / ".agents/skills" / m[2],
                "存在无法安全迁移的链接，已停止")
        return {"link": True}
    if not p.exists():
        return None
    if m and not m[3] and p.is_dir():
        return None
    require(p.is_file() and p.stat().st_size <= MAX_ITEM, "只允许不超过 2 MiB 的普通配置文件")
    fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as stream:
        st = os.fstat(fd)
        require(stat.S_ISREG(st.st_mode) and st.st_nlink == 1, "跳过硬链接或非普通文件")
        raw = stream.read(MAX_ITEM + 1)
    require(len(raw) <= MAX_ITEM and b"\x00" not in raw, "检测到过大或二进制文件")
    try:
        parts = portable(raw.decode("utf-8"), home)
    except UnicodeError:
        raise Problem("不支持非 UTF-8 文件") from None
    return {"parts": parts, "exec": bool(st.st_mode & 0o100)}


def validate(home, files):
    require(isinstance(files, dict) and len(files) <= 30000, "快照过大")
    seen = set()
    for name, item in files.items():
        require(isinstance(name, str) and len(name) <= 900 and isinstance(item, dict), "无效配置记录")
        group(name)
        norm = unicodedata.normalize("NFD", name).casefold()
        require(norm not in seen, "目标路径有大小写冲突")
        seen.add(norm)
        # Validate syntax without following local links for unselected groups.
        require(all(x not in ("", ".", "..") and not re.search(r"[\x00-\x1f\x7f:]", x)
                    for x in name.split("/")), "无效路径")
        m = SKILL.fullmatch(name)
        if m and not m[3]:
            require(m[1] != ".agents" and item == {"link": True}
                    and f".agents/skills/{m[2]}/SKILL.md" in files, "Skill 引用缺少共享源")
        else:
            require(set(item) == {"parts", "exec"} and type(item["exec"]) is bool
                    and isinstance(item["parts"], list) and 0 < len(item["parts"]) < 100000
                    and all(isinstance(x, str) and "\x00" not in x for x in item["parts"])
                    and len(str(home).join(item["parts"]).encode()) <= MAX_ITEM, "配置内容格式无效")
    for path in seen:
        parts = path.split("/")
        require(not any("/".join(parts[:i]) in seen for i in range(1, len(parts))),
                "同一路径不能同时是文件和目录")


def walk_failed(exc):
    raise exc


def paths(home, selected):
    names = []
    for key in sorted(selected):
        if key.startswith("file:"):
            require(key[5:] in (path for k, paths_ in FIXED.items() if k != "tools" for path in paths_),
                    "文件不在允许列表中")
            names.append(key[5:])
            continue
        require(valid_selection(key), "无效同步范围")
        if key in FIXED:
            names.extend(FIXED[key])
            continue
        kind, label = key.split(":", 1)
        if kind == "profile":
            folder = home_path(home, ".config/kitmirror/profiles/" + label)
            require(not folder.is_symlink(), "Profile 不能是链接")
            if folder.is_dir():
                names.extend(str(p.relative_to(home)) for p in folder.iterdir()
                             if PROFILE.fullmatch(str(p.relative_to(home))) and not p.name.startswith("."))
            continue
        for app in APPS:
            p = home_path(home, f"{app}/skills/{label}")
            if p.is_symlink():
                names.append(str(p.relative_to(home)))
                continue
            if not p.is_dir():
                continue
            for folder, dirs, files in os.walk(p, onerror=walk_failed):
                dirs[:] = [d for d in dirs if not d.startswith(".") and d.casefold() not in EXCLUDES
                           and not (Path(folder) / d).is_symlink()]
                for file in files:
                    path = Path(folder) / file
                    if allowed_text(str(path.relative_to(p))):
                        names.append(str(path.relative_to(home)))
    return sorted(n for n in set(names) if os.path.lexists(home_path(home, n)))


def scan(home, selected):
    items = {n: read_item(home, n) for n in paths(home, selected)}
    items = {k: v for k, v in items.items() if v is not None}
    validate(home, items)
    return items


def install(home, path, item):
    target = home_path(home, path)
    if item is None:
        require(target.is_symlink() or target.is_file(), "拒绝删除目录")
        target.unlink()
    elif item.get("link"):
        src = home_path(home, ".agents/skills/" + target.name)
        require(not src.is_symlink() and (src / "SKILL.md").is_file(), "请先接收 Skill 源")
        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        require(not os.path.lexists(target), "链接目标已被占用")
        target.symlink_to(os.path.relpath(src, target.parent))
    else:
        require(not target.is_symlink(), "拒绝覆盖链接")
        atomic(target, str(home).join(item["parts"]).encode(), 0o700 if item["exec"] else 0o600)
