"""On-demand plain-text previews. Never include raw account files or shell values."""
import json
import re

from .catalog import group, read_item
from .common import require
from .portable import PEACE

SENSITIVE = re.compile(
    r"(?i)(pass(word|wd)?|bearer|authorization|cookie|credential|e-?mail|account|private|secret|"
    r"api[-_ ]?key|key[-_ ]?id|access[-_ ]?key|signing|token|session|auth|header|endpoint|proxy|"
    r"login|client[-_ ]?id|username|password|密钥|口令|密码|凭据|邮箱|账号|\bssh-|-----BEGIN|"
    r"[\w.%-]+@[\w.-]+\.[a-z]{2,}|[a-z0-9_+/-]{32,}|(?:\d{1,3}\.){3}\d{1,3}|://[^\s/]+@)"
)
LIMIT = 48_000


def hide(data, inside=False):
    if isinstance(data, dict):
        return {k: ("•••" if SENSITIVE.search(k) or k.lower() in ("env", "args", "environment", "variables")
                    else hide(v, inside)) for k, v in data.items() if not SENSITIVE.search(str(k)) or len(k) < 32}
    if isinstance(data, list):
        return [hide(value, inside) for value in data]
    return "•••" if isinstance(data, str) and SENSITIVE.search(data) else data


def redact(text):
    result, pem = [], False
    for line in text.splitlines():
        if "-----BEGIN" in line:
            pem = True
        result.append("•••" if pem or SENSITIVE.search(line) else line)
        if "-----END" in line:
            pem = False
    return "\n".join(result)


def preview_file(engine, path, remote=False):
    category = group(path)
    require(category not in ("accounts", "shell"), "账号及 Shell 配置只显示路径，禁止预览正文")
    if remote:
        require(engine.cfg, "请先连接私有仓库")
        engine.fetch()
        item = engine.doc["files"].get(path)
    else:
        item = read_item(engine.home, path)
    require(item is not None, "该文件不存在，请刷新范围")
    if item.get("link"):
        return dict(path=path, content="指向同名共享 Skill 的相对链接", truncated=False)
    text = "~".join(item["parts"])
    if path.endswith(".json"):
        try:
            text = json.dumps(hide(json.loads(text)), ensure_ascii=False, indent=2)
        except (ValueError, RecursionError):
            text = "无法安全解析 JSON，已隐藏正文。"
    text = redact(text)
    if path == PEACE:
        text = "仅显示可迁移偏好。代理、设备与会话留在原机。\n" + text
    return dict(path=path, content=text[:LIMIT], truncated=len(text) > LIMIT)
