import contextlib
import fcntl
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

SCHEMA = 1
MAX_ITEM = 2 * 1024 * 1024
MAX_BUNDLE = 96 * 1024 * 1024


class Problem(Exception):
    """Only public, non-sensitive explanations may be shown to callers."""


def require(ok, message):
    if not ok:
        raise Problem(message)


def pack(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


def digest(value):
    return hashlib.sha256(pack(value)).hexdigest()


def read_json(path, default=None):
    if not path.exists():
        return default
    return json.loads(path.read_bytes())


def atomic(path, data, mode=0o600):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as out:
            os.fchmod(fd, mode)
            out.write(data)
            out.flush()
            os.fsync(fd)
        os.replace(name, path)
    finally:
        if os.path.lexists(name):
            os.unlink(name)


def cli_environment(home):
    """Use the same local CLI installation for inventory, account checks and plugins."""
    env = dict(os.environ)
    paths = [home / ".local/bin", home / ".agents/bin"]
    nvm = home / ".nvm/versions/node"
    if nvm.is_dir():
        runtimes = [p for p in nvm.glob("v*") if re.fullmatch(r"v\d{1,4}(?:\.\d{1,4}){0,2}", p.name)]
        runtimes.sort(key=lambda p: tuple(map(int, p.name[1:].split("."))), reverse=True)
        paths.extend(p / "bin" for p in runtimes if (p / "bin").is_dir())
    paths.extend(Path(p) for p in env.get("PATH", "").split(os.pathsep) if os.path.isabs(p))
    env["PATH"] = os.pathsep.join(dict.fromkeys(map(str, paths)))
    return env


def run(args, data=b"", env=None, timeout=90, reason=None):
    # Never forward tool output. Git and parsers may echo credentials or file content.
    try:
        result = subprocess.run([str(a) for a in args], input=data, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, env=env, timeout=timeout, check=False)
    except (OSError, subprocess.TimeoutExpired):
        raise Problem(reason or f"{Path(args[0]).name} 不可用或超时") from None
    require(result.returncode == 0, reason or f"{Path(args[0]).name} 运行失败")
    return result.stdout


def state_root(home):
    p = home / ".kitmirror"
    require(not p.is_symlink(), "本机状态目录不能是链接")
    p.mkdir(mode=0o700, exist_ok=True)
    require(p.stat().st_uid == os.getuid() and not p.stat().st_mode & 0o077,
            "请确保本机状态目录只允许本人访问")
    return p


@contextlib.contextmanager
def exclusive(root):
    with (root / "lock").open("a") as stream:
        try:
            fcntl.flock(stream.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Problem("同步正在进行，请稍后重试") from None
        yield


def home_path(home, name):
    parts = name.split("/")
    require(all(p not in ("", ".", "..") and not re.search(r"[\x00-\x1f\x7f:]", p)
                and p.casefold() != ".git" for p in parts), "配置路径无效")
    p = home
    for piece in parts[:-1]:
        p = p / piece
        require(not p.is_symlink() and (not p.exists() or p.is_dir()), "目标父目录有链接或占用")
    return p / parts[-1]
