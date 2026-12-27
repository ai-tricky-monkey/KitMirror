"""Encrypted snapshots in a bare Git cache. No plaintext Git working tree."""
import base64
import gzip
import io
import json
import os
import re
import tempfile
from pathlib import Path

from . import github, software
from .catalog import validate
from .common import MAX_BUNDLE, SCHEMA, Problem, atomic, digest, pack, require, run

REF = "refs/heads/main"
SLUG = r"[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,99}"


def public_card(key):
    return base64.urlsafe_b64encode(pack(key)).decode()


def parse_card(value):
    require(len(value) < 4096, "配对码过长")
    try:
        key = json.loads(base64.urlsafe_b64decode(value))
    except (ValueError, TypeError):
        raise Problem("配对码无效") from None
    check_key(key)
    return key


def check_key(k):
    require(isinstance(k, dict) and set(k) == {"age", "sign"} and
            re.fullmatch(r"age1pq1[a-z0-9]{1800,2200}", k["age"]) and
            re.fullmatch(r"ssh-ed25519 [A-Za-z0-9+/]{68}", k["sign"]), "设备公钥无效")


class Keys:
    def __init__(self, root):
        self.root = root
        self.age = root / "identity.agekey"
        self.signer = root / "device"
        if not self.age.exists() and not self.signer.exists():
            require(not (root / "state.json").exists(), "设备密钥丢失，请从备份恢复或重新配对")
            run(["age-keygen", "-pq", "-o", self.age], reason="请安装 age 1.3 或以上版本")
            run(["ssh-keygen", "-q", "-t", "ed25519", "-C", "PeaceRelay", "-N", "", "-f", self.signer])
        for p in (self.age, self.signer):
            require(p.is_file() and not p.is_symlink() and not p.stat().st_mode & 0o077,
                    "设备密钥缺失或权限过宽")
        self.key = {"age": run(["age-keygen", "-y", self.age]).decode().strip(),
                    "sign": " ".join(run(["ssh-keygen", "-y", "-P", "", "-f", self.signer])
                                     .decode().split()[:2])}
        check_key(self.key)
        self.id = digest(self.key)[:16]

    def seal(self, value, members):
        recipients = []
        for k in members.values():
            check_key(k)
            recipients.extend(["-r", k["age"]])
        raw = pack(value)
        require(len(raw) <= MAX_BUNDLE, "同步数据超过 96 MiB，请缩小范围")
        return run(["age", "-e"] + recipients, gzip.compress(raw, compresslevel=4))

    def open(self, cipher):
        raw = run(["age", "-d", "-i", self.age], cipher,
                  reason="当前设备不能解密，请确认已配对且未被移除")
        with gzip.GzipFile(fileobj=io.BytesIO(raw)) as stream:
            body = stream.read(MAX_BUNDLE + 1)
        require(len(body) <= MAX_BUNDLE, "解密数据超出限制")
        return json.loads(body)

    def sign(self, message, purpose):
        return run(["ssh-keygen", "-Y", "sign", "-f", self.signer, "-n", "kitmirror-" + purpose],
                   message).decode()

    def verify(self, key, message, sig, purpose):
        check_key(key)
        with tempfile.TemporaryDirectory(dir=self.root) as temp:
            allowed, signature = Path(temp) / "trusted", Path(temp) / "signature"
            atomic(allowed, ("device " + key["sign"] + "\n").encode())
            atomic(signature, sig.encode())
            run(["ssh-keygen", "-Y", "verify", "-I", "device", "-n", "kitmirror-" + purpose,
                 "-f", allowed, "-s", signature], message, reason="签名校验失败，不应用远端变更")


class Vault:
    def __init__(self, home, root, cfg, keys):
        self.home, self.root, self.cfg, self.keys = home, root, cfg, keys
        self.cache = root / "cache.git"
        self.remote = cfg["remote"]
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(GIT_TERMINAL_PROMPT="0", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_AUTHOR_NAME="PeaceRelay", GIT_COMMITTER_NAME="PeaceRelay",
                        GIT_AUTHOR_EMAIL="device@peacerelay.invalid", GIT_COMMITTER_EMAIL="device@peacerelay.invalid")
        if cfg.get("offline"):
            require(Path(self.remote).is_absolute() and Path(self.remote).is_dir(), "测试仓库不存在")
        else:
            require(re.fullmatch(SLUG, self.remote) and ".." not in self.remote, "使用 GitHub 所有者/仓库名")
            self.remote = "https://github.com/" + self.remote + ".git"
            self.env = github.environment(root, cfg.get("github_source", "cli"), self.env)
        if not self.cache.is_dir():
            run(["git", "init", "--bare", "--quiet", self.cache], env=self.env)

    def privacy(self):
        if self.cfg.get("offline"):
            return
        env = dict(self.env, GH_HOST="github.com", GH_PROMPT_DISABLED="1")
        if self.cfg.get("github_id"):
            github.account(env, self.cfg["github_id"])
        meta = json.loads(run(["gh", "api", "--hostname", "github.com", "repos/" + self.cfg["remote"]],
                              env=env, reason="无法访问仓库，请检查 GitHub CLI 账号和仓库权限"))
        require(meta["private"] is True and not meta.get("disabled") and meta["full_name"].lower() == self.cfg["remote"].lower()
                and not meta["fork"] and not meta["archived"], "只接受可用的 GitHub 私有非派生仓库")
        if self.cfg.get("repo_id"):
            require(self.cfg["repo_id"] == meta["id"], "仓库身份变化，已暂停")
        self.cfg["repo_id"] = meta["id"]

    def git(self, *args, data=b"", reason="Git 操作失败，请检查网络及授权"):
        protocol = "file" if self.cfg.get("offline") else "https"
        return run(["git", "--git-dir", self.cache, "-c", "core.hooksPath=/dev/null",
                    "-c", "protocol.allow=never", "-c", f"protocol.{protocol}.allow=always",
                    "-c", "credential.helper=!gh auth git-credential", "-c", "http.followRedirects=false",
                    *args], data, self.env, reason=reason)

    def fetch(self):
        self.privacy()
        heads = self.git("ls-remote", "--heads", self.remote).decode().splitlines()
        if not any(row.endswith("\t" + REF) for row in heads):
            require(not heads and not self.cfg.get("last"), "缺少主分支，拒绝初始化非空或已回退仓库")
            require(self.cfg["owner"] == self.keys.key, "请等待首台设备发布并完成配对")
            return "", {"files": {}, "members": {self.keys.id: self.keys.key}, "epoch": 0}
        self.git("fetch", "--no-tags", "--quiet", self.remote, REF)
        oid = self.git("rev-parse", "FETCH_HEAD").decode().strip()
        if self.cfg.get("last"):
            self.git("merge-base", "--is-ancestor", self.cfg["last"], oid, reason="远端历史已被改写，已暂停")
        require(self.git("ls-tree", "--name-only", oid) == b"vault.age\n", "远端目录格式无效")
        require(int(self.git("cat-file", "-s", oid + ":vault.age")) <= MAX_BUNDLE, "远端快照过大")
        doc = self.keys.open(self.git("show", oid + ":vault.age"))
        require(doc["schema"] == SCHEMA, "快照格式不兼容，请先升级客户端")
        members = doc["members"]
        require(1 <= len(members) <= 100, "设备数量不正确")
        for id_, key in members.items():
            check_key(key)
            require(digest(key)[:16] == id_, "设备标识不匹配")
        owner = self.cfg["owner"]
        require(owner in members.values() and members.get(self.keys.id) == self.keys.key,
                "本机或主设备不在授权列表中")
        require(doc["epoch"] >= self.cfg.get("epoch", 0), "设备列表已经过期")
        self.keys.verify(owner, pack([doc["epoch"], members]), doc["approval"], "members")
        sig = doc.pop("signature")
        self.keys.verify(members[doc["writer"]], pack(doc), sig, "snapshot")
        require(doc["parent"] == self.git("show", "-s", "--format=%P", oid).decode().strip(),
                "远端快照与历史不一致")
        validate(self.home, doc["files"])
        software.validate_environment(doc)
        self.cfg.update(last=oid, epoch=doc["epoch"])
        return oid, doc

    def commit(self, payload, name, ref, parent, label):
        blob = self.git("hash-object", "-w", "--stdin", data=payload).strip()
        tree = self.git("mktree", data=b"100644 blob " + blob + b"\t" + name + b"\n").decode().strip()
        args = ["-p", parent] if parent else []
        oid = self.git("commit-tree", tree, *args, "-m", label).decode().strip()
        self.privacy()
        self.git("push", "--quiet", self.remote, oid + ":" + ref,
                 reason="推送未成功，远端可能已更新。请拉取后解决冲突并重新预览")
        return oid

    def publish(self, parent, doc, change_members=False):
        validate(self.home, doc["files"])
        software.validate_environment(doc)
        if change_members or not doc.get("approval"):
            require(self.cfg["owner"] == self.keys.key, "只有主设备可以调整配对")
            doc["epoch"] += 1
            doc["approval"] = self.keys.sign(pack([doc["epoch"], doc["members"]]), "members")
        doc.update(schema=SCHEMA, parent=parent, writer=self.keys.id)
        doc["signature"] = self.keys.sign(pack(doc), "snapshot")
        data = self.keys.seal(doc, doc["members"])
        require(len(data) <= MAX_BUNDLE, "加密文件过大")
        oid = self.commit(data, b"vault.age", REF, parent, "Update encrypted configuration")
        self.cfg.update(last=oid, epoch=doc["epoch"])
        return oid

    def record(self, entry, members):
        ref = "refs/heads/events/" + self.keys.id
        line = self.git("ls-remote", self.remote, ref).decode().strip()
        parent = ""
        if line:
            self.git("fetch", "--no-tags", "--quiet", self.remote, ref)
            parent = self.git("rev-parse", "FETCH_HEAD").decode().strip()
        payload = self.keys.seal({"event": entry, "signature": self.keys.sign(pack(entry), "event")}, members)
        self.commit(payload, b"event.age", ref, parent, "Record encrypted sync event")
