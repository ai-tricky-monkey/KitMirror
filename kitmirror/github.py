"""GitHub account selection. Only the official gh client handles authentication."""
import json
import os
import re

from .common import pack, require, run

LOGIN = r"[A-Za-z0-9][A-Za-z0-9-]{0,38}"
REPO = r"[A-Za-z0-9_.-]{1,99}"


def environment(root, source, base=None):
    require(source in ("app", "cli"), "未知 GitHub 登录方式")
    env = dict(os.environ if base is None else base)
    env.update(GH_HOST="github.com", GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1")
    for key in ("GH_DEBUG", "DEBUG", "GH_FORCE_TTY", "GH_REPO"):
        env.pop(key, None)
    if source == "app":
        path = root / "github"
        require(not path.is_symlink(), "GitHub 登录目录异常")
        path.mkdir(mode=0o700, exist_ok=True)
        require(path.stat().st_uid == os.getuid() and not path.stat().st_mode & 0o077,
                "请确保 GitHub 登录目录只允许本人访问")
        for key in ("GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"):
            env.pop(key, None)
        env["GH_CONFIG_DIR"] = str(path)
    return env


def api(env, *args, body=b"", reason="GitHub 请求失败，请检查登录状态和仓库权限"):
    return json.loads(run(["gh", "api", "--hostname", "github.com", *args], data=body,
                          env=env, reason=reason))


def account(env, expected=None):
    user = api(env, "user", "--jq", "{login: .login, id: .id}",
               reason="无法读取 GitHub 账号，请先登录并检查网络")
    login, uid = user.get("login"), user.get("id")
    require(isinstance(login, str) and re.fullmatch(LOGIN, login) and type(uid) is int and uid > 0,
            "GitHub 账号信息无效")
    require(expected is None or expected == uid, "GitHub 账号已切换，请恢复原账号或重新选择仓库")
    return dict(login=login, id=uid)


def repositories(root, source):
    env = environment(root, source)
    user = account(env)
    pages = api(env, "user/repos?visibility=private&per_page=100&sort=updated", "--paginate", "--slurp")
    allowed = set()
    for page in pages:
        for repo in page:
            name = repo.get("full_name", "")
            if (repo.get("private") is True and not repo.get("archived") and not repo.get("fork")
                    and not repo.get("disabled") and re.fullmatch(LOGIN + "/" + REPO, name)
                    and ".." not in name):
                allowed.add(name)
    account(env, user["id"])
    return dict(github=user, source=source, repositories=sorted(allowed, key=str.lower))


def create(root, source, uid, name):
    require(type(uid) is int and uid > 0, "请先确认 GitHub 账号")
    require(re.fullmatch(REPO, name) and not name.startswith(".") and ".." not in name
            and not name.lower().endswith(".git"), "私有仓库名无效")
    env = environment(root, source)
    user = account(env, uid)
    expected = user["login"] + "/" + name
    repo = api(env, "user/repos", "--method", "POST", "--input", "-",
               body=pack(dict(name=name, private=True, auto_init=False)),
               reason="未能确认私库创建结果，请刷新列表检查同名仓库或创建权限")
    require(repo.get("private") is True and repo.get("full_name", "").lower() == expected.lower()
            and repo.get("owner", {}).get("id") == uid, "无法核对仓库归属或隐私状态，未连接")
    return dict(github=user, source=source, created=repo["full_name"])
