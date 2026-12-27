"""Per-path three-way sync, explicit publication and local recovery."""
import os
import time
import uuid
from pathlib import Path

from .catalog import catalog, group, install, read_item, scan, valid_selection
from .common import SCHEMA, Problem, atomic, digest, pack, read_json, require
from .vault import Keys, Vault, parse_card, public_card


def fingerprint(item):
    return digest(item) if item is not None else None


def classify(base, local, remote):
    if local == remote:
        return "equal"
    if local == base:
        return "download" if remote else "removed_cloud"
    if remote == base:
        return "upload" if local else "removed_local"
    return "conflict"


class Engine:
    def __init__(self, home, root):
        self.home, self.root = home, root
        self.file = root / "state.json"
        self.cfg = read_json(self.file)
        if self.cfg:
            require(self.cfg["schema"] == SCHEMA, "请升级客户端，无法识别本机状态")

    def identity(self):
        keys = Keys(self.root)
        return {"id": keys.id, "card": public_card(keys.key)}

    def init(self, remote, owner=None, offline=False):
        require(not self.cfg, "当前设备已连接，请勿重复初始化")
        keys = Keys(self.root)
        owner_key = parse_card(owner) if owner else keys.key
        self.cfg = dict(schema=SCHEMA, remote=remote, offline=offline, owner=owner_key, id=keys.id,
                        selected=[], base={}, skipped={}, known=[], events=[], pending=[],
                        interval=0, share_events=False, approved=[], members=[], last="")
        vault = Vault(self.home, self.root, self.cfg, keys)
        vault.privacy()
        if not owner:
            require(not vault.git("ls-remote", "--heads", vault.remote),
                    "仓库已初始化，请使用主设备的配对码接入")
        self.save()
        return self.status()

    def save(self):
        atomic(self.file, pack(self.cfg))

    def status(self):
        choices = catalog(self.home)
        cfg = self.cfg or {}
        for key in cfg.get("known", []) + cfg.get("selected", []):
            choices.setdefault(key, dict(id=key, title=key.split(":")[-1], count=0))
        return {"configured": bool(cfg), "catalog": list(choices.values()), "remote": cfg.get("remote", ""),
                "owner": bool(cfg) and digest(cfg["owner"])[:16] == cfg["id"],
                **{k: cfg.get(k, d) for k, d in dict(selected=[], events=[], pending=[], id="",
                    members=[], interval=0, last="", share_events=False, approved=[]).items()}}

    def configure(self, groups=None, interval=None, events=None):
        if groups is not None:
            require(all(valid_selection(g) for g in groups), "选择包含不支持的项目")
            self.cfg["selected"] = sorted(set(groups))
            self.cfg["pending"] = [r for r in self.cfg["pending"] if group(r["path"]) in groups]
            self.cfg["approved"] = sorted(set(self.cfg["approved"]).intersection(groups))
        if interval is not None:
            require(interval in (0, 5, 15, 30, 60, 240), "定时间隔无效")
            self.cfg["interval"] = interval
        if events is not None:
            self.cfg["share_events"] = bool(events)
        self.save()
        return self.status()

    def fetch(self):
        self.keys = Keys(self.root)
        require(self.keys.id == self.cfg["id"], "本机密钥不匹配")
        self.vault = Vault(self.home, self.root, self.cfg, self.keys)
        self.head, self.doc = self.vault.fetch()
        self.cfg["known"] = sorted(set(group(k) for k in self.doc["files"]))
        self.cfg["members"] = sorted(self.doc["members"])
        self.save()

    def member(self, add=None, remove=None):
        self.fetch()
        require(self.head, "请先确认并发布首个快照")
        members = self.doc["members"]
        if add:
            k = parse_card(add)
            device = digest(k)[:16]
            require(device not in members and len(members) < 100, "已配对或设备已满")
            members[device] = k
        else:
            require(remove in members and remove != self.keys.id, "不可移除此设备")
            del members[remove]
        self.head = self.vault.publish(self.head, self.doc, change_members=True)
        self.cfg["members"] = sorted(members)
        self.event("pair" if add else "revoke", 1)
        return self.status()

    def event(self, action, count):
        entry = dict(action=action, count=count, time=int(time.time()), device=self.cfg["id"],
                     version=self.head[:10], pending=len(self.cfg["pending"]))
        self.cfg["events"] = ([entry] + self.cfg["events"])[:100]
        self.save()
        if self.cfg["share_events"] and self.head and self.cfg["approved"]:
            try:
                self.vault.record(entry, self.doc["members"])
            except Problem:
                entry["event_failed"] = True
                self.save()

    def compare(self):
        active = self.cfg["selected"]
        self.local = scan(self.home, active)
        self.remote = self.doc["files"]
        self.base = self.cfg["base"]
        names = sorted(k for k in set(self.local) | set(self.remote) | set(self.base) if group(k) in active)
        self.rows = []
        for name in names:
            a, b = fingerprint(self.local.get(name)), fingerprint(self.remote.get(name))
            ancestor = self.base.get(name)
            decision = classify(ancestor, a, b)
            if decision == "equal":
                if a is None:
                    self.base.pop(name, None)
                else:
                    self.base[name] = a
                self.cfg["skipped"].pop(name, None)
                continue
            key = digest([name, ancestor, a, b, self.head])[:24]
            if self.cfg["skipped"].get(name) == digest([a, b]):
                decision = "skipped"
            self.rows.append(dict(path=name, state=decision, id=key))
        self.cfg["pending"] = self.rows

    def write(self, changes):
        if not changes:
            return
        before = {p: self.local.get(p) for p in changes}
        for path, old in before.items():
            require(read_item(self.home, path) == old, "本机文件已变化，请重新比较")
        checkpoint = str(time.time_ns()) + "-" + uuid.uuid4().hex[:8]
        recovery = dict(before=before, after={p: fingerprint(x) for p, x in changes.items()})
        cipher = self.keys.seal(recovery, {self.keys.id: self.keys.key})
        atomic(self.root / "backups" / (checkpoint + ".age"), cipher)
        self.cfg["backup"] = checkpoint
        self.save()
        for path, item in sorted(changes.items(), key=lambda pair: bool(pair[1] and pair[1].get("link"))):
            require(read_item(self.home, path) == before[path], "应用期间文件变化，保留备份，请重试")
            install(self.home, path, item)
            require(read_item(self.home, path) == item, "写入后校验失败，保留备份")
            self.base[path] = fingerprint(item)
            self.cfg["skipped"].pop(path, None)
            self.save()

    def restore(self):
        self.keys = Keys(self.root)
        checkpoint = self.cfg.get("backup")
        require(checkpoint, "没有可恢复的备份")
        restore = self.keys.open((self.root / "backups" / (checkpoint + ".age")).read_bytes())
        self.base = self.cfg["base"]
        self.local = {p: read_item(self.home, p) for p in restore["before"]}
        changes = {p: v for p, v in restore["before"].items() if self.local[p] != v}
        require(all(fingerprint(self.local[p]) == restore["after"][p] for p in changes),
                "备份后文件已被编辑，请先手动检查")
        require(all(v is not None for v in changes.values()),
                "上次拉取新增了文件，自动恢复不会批量删除，请逐项处理")
        self.write(changes)
        for p in changes:
            self.base[p] = restore["after"][p]
        self.save()
        return {"restored": len(changes)}

    def pull(self, dry=False):
        self.fetch()
        self.compare()
        apply = {r["path"]: self.remote[r["path"]] for r in self.rows if r["state"] == "download"}
        if not dry:
            self.write(apply)
            if apply:
                self.compare()
            self.event("pull", len(apply))
        else:
            self.save()
        return self.status()

    def resolve(self, row_id, choice):
        self.fetch()
        self.compare()
        row = next((r for r in self.rows if r["id"] == row_id), None)
        require(row, "冲突内容已变化，请刷新后重新选择")
        p = row["path"]
        if choice == "cloud":
            require(p in self.remote, "云端已删除，请明确选择确认单项删除")
            self.write({p: self.remote[p]})
        elif choice == "delete":
            require(p not in self.remote and p in self.local, "无法确认此删除")
            self.write({p: None})
        elif choice == "local":
            self.base[p] = fingerprint(self.remote.get(p))
            self.cfg["skipped"].pop(p, None)
        elif choice == "skip":
            self.cfg["skipped"][p] = digest([fingerprint(self.local.get(p)), fingerprint(self.remote.get(p))])
        elif choice == "exclude":
            self.configure([k for k in self.cfg["selected"] if k != group(p)])
        else:
            raise Problem("选项无效")
        self.compare()
        self.event("resolve-" + choice, 1)
        return self.status()

    def publish(self, confirmation=None):
        self.fetch()
        self.compare()
        self.save()
        require(self.cfg["selected"], "请先选定范围")
        conflicts = [r for r in self.rows if r["state"] in ("conflict", "removed_cloud", "download")]
        require(not conflicts, "远端有更新，请先拉取并处理待办，未推送")
        outgoing = [r for r in self.rows if r["state"] in ("upload", "removed_local")]
        require(outgoing, "没有可推送的变更")
        review = digest([self.cfg["remote"], self.head, self.cfg["selected"], outgoing,
                         self.cfg["members"]])[:24]
        if not confirmation:
            return dict(review=review, remote=self.cfg["remote"], rows=outgoing,
                        groups=self.cfg["selected"], devices=self.cfg["members"])
        require(confirmation == review, "范围、设备或内容已变化，请重新预览")
        for r in outgoing:
            p = r["path"]
            if p in self.local:
                self.remote[p] = self.local[p]
            else:
                self.remote.pop(p)
        self.head = self.vault.publish(self.head, self.doc)
        for r in outgoing:
            p = r["path"]
            self.base[p] = fingerprint(self.local.get(p))
        self.cfg["approved"] = list(self.cfg["selected"])
        self.compare()
        self.event("push", len(outgoing))
        return self.status()
