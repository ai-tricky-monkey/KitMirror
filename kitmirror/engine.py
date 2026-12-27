"""Per-path three-way sync, explicit publication and local recovery."""
import time
import uuid

from . import audit, github, software
from .catalog import FIXED, available_files, catalog, group, install, read_item, scan
from .scope import (details, expanded, includes, manifest, merged_manifest, names, selected_names,
                    software_selected, validate_scope)
from .tools import INVENTORY, inventory
from .portable import BUNDLE_GROUPS, PROFILE_FILE, settings_key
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
        self.local_scope = root / "scope.json"
        self.cfg = read_json(self.file)
        if self.cfg:
            require(self.cfg["schema"] == SCHEMA, "请升级客户端，无法识别本机状态")
            self.cfg.update(details(self.cfg))
            if any("can_upload" not in r for r in self.cfg["pending"]):
                self.cfg["pending"] = []
        self.scope = self.cfg if self.cfg else details(read_json(self.local_scope, {}))

    def identity(self):
        keys = Keys(self.root)
        return {"id": keys.id, "card": public_card(keys.key)}

    def init(self, remote, owner=None, offline=False, source="cli", uid=None):
        require(not self.cfg, "当前设备已连接，请勿重复初始化")
        user = {} if offline else github.account(github.environment(self.root, source), uid)
        keys = Keys(self.root)
        owner_key = parse_card(owner) if owner else keys.key
        cfg = dict(schema=SCHEMA, remote=remote, offline=offline, owner=owner_key, id=keys.id,
                        github_source=source, github_id=user.get("id"), github_login=user.get("login", ""),
                        **details(self.scope), base={}, skipped={}, known=[], events=[], pending=[],
                        interval=0, share_events=False, approved=[], members=[], last="")
        vault = Vault(self.home, self.root, cfg, keys)
        vault.privacy()
        if not owner:
            require(not vault.git("ls-remote", "--heads", vault.remote),
                    "仓库已初始化，请使用主设备的配对码接入")
        elif not offline:
            # Enrolling against an existing vault is read-only and must prove
            # privacy, membership, owner signature and decryptability first.
            _, doc = vault.fetch()
            cfg["members"] = sorted(doc["members"])
            cfg["known"] = sorted(set(group(k) for k in doc["files"]))
            cfg["remote_files"] = sorted(doc["files"])
            cfg["remote_versions"] = doc.get("versions", {})
            cfg["remote_software"] = sorted(manifest(doc["files"].get(INVENTORY), self.home))
        self.cfg = self.scope = cfg
        self.save()
        return self.status()

    def save(self):
        atomic(self.file, pack(self.cfg))

    def status(self):
        local = available_files(self.home)
        choices = catalog(self.home, local)
        cfg = self.cfg or {}
        for key in cfg.get("known", []) + self.scope["selected"]:
            if key.startswith(("file:", "package:", "settings:")):
                continue
            choices.setdefault(key, dict(id=key, title=key.split(":")[-1], count=0))
        options = {k: list(v) for k, v in FIXED.items() if k != "tools"}
        extra = {p for p in local if PROFILE_FILE.fullmatch(p)}
        extra.update(p for p in cfg.get("remote_files", []) if PROFILE_FILE.fullmatch(p))
        extra.update(k[5:] for k in self.scope["selected"] if k.startswith("file:") and PROFILE_FILE.fullmatch(k[5:]))
        options["peaceclaude"] += sorted(extra)
        return {"configured": bool(cfg), "catalog": list(choices.values()), "remote": cfg.get("remote", ""),
                "owner": bool(cfg) and digest(cfg["owner"])[:16] == cfg["id"],
                "github_login": cfg.get("github_login", ""), "check_accounts": cfg.get("check_accounts", False),
                "remote_versions": cfg.get("remote_versions", {}),
                **details(self.scope), "known": cfg.get("known", []),
                "remote_files": cfg.get("remote_files", []), "remote_software": cfg.get("remote_software", []),
                "local_files": sorted(local - {INVENTORY}),
                "options": options, "associations": BUNDLE_GROUPS,
                **{k: cfg.get(k, d) for k, d in dict(events=[], pending=[], id="",
                    members=[], interval=0, last="", share_events=False, approved=[]).items()}}

    def configure(self, groups=None, interval=None, events=None, upload=None, download=None, accounts=None):
        if groups is not None:
            upload = download = groups
        if upload is not None or download is not None:
            new = details(dict(upload=validate_scope(upload if upload is not None else self.scope["upload"]),
                               download=validate_scope(download if download is not None else self.scope["download"])))
            self.scope.update(new)
            if not self.cfg:
                atomic(self.local_scope, pack(new))
                return self.status()
            self.cfg["pending"] = []
            self.cfg["approved"] = sorted(set(self.cfg["approved"]).intersection(new["upload"]))
        require(self.cfg, "请先连接私有配置仓库")
        if interval is not None:
            require(interval in (0, 5, 15, 30, 60, 240), "定时间隔无效")
            self.cfg["interval"] = interval
        if accounts is not None:
            self.cfg["check_accounts"] = bool(accounts)
        if events is not None:
            self.cfg["share_events"] = bool(events)
        self.save()
        return self.status()

    def fetch(self):
        self.keys = Keys(self.root)
        require(self.keys.id == self.cfg["id"], "本机密钥不匹配")
        self.vault = Vault(self.home, self.root, self.cfg, self.keys)
        self.head, self.doc = self.vault.fetch()
        self.cfg["remote_versions"] = self.doc.get("versions", {})
        self.cfg["known"] = sorted(set(group(k) for k in self.doc["files"]))
        self.cfg["members"] = sorted(self.doc["members"])
        self.cfg["remote_files"] = sorted(self.doc["files"])
        self.cfg["remote_software"] = sorted(manifest(self.doc["files"].get(INVENTORY), self.home))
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

    def compare(self, include_upload=True, include_download=True):
        up, down = expanded(self.cfg["upload"]), expanded(self.cfg["download"])
        scanning = (up if include_upload else set()) | (down if include_download else set())
        active = {g for g in scanning if g != "tools" and not g.startswith("package:")}
        self.local = scan(self.home, active)
        self.remote = self.doc["files"]
        self.base = self.cfg["base"]
        paths_ = sorted(k for k in set(self.local) | set(self.remote) | set(self.base)
                        if k != INVENTORY and includes(active, k))
        self.rows = []
        for name in paths_:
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
            can_upload, can_download = includes(up, name), includes(down, name)
            if decision in ("download", "removed_cloud") and not can_download:
                if a is None:
                    continue
                decision = "conflict"
            if decision in ("upload", "removed_local") and not can_upload:
                if b is None:
                    continue
                decision = "conflict"
            key = digest([name, ancestor, a, b, self.head, can_upload, can_download])[:24]
            if self.cfg["skipped"].get(name) == digest([a, b]):
                decision = "skipped"
            self.rows.append(dict(path=name, state=decision, id=key,
                                  can_upload=can_upload, can_download=can_download))
        self.software_changes(up if include_upload else set(), down if include_download else set())
        # Retain outstanding decisions for the direction outside this operation.
        retained = [r for r in self.cfg["pending"] if
                    (not include_upload and r.get("can_upload") and not r.get("can_download")) or
                    (not include_download and r.get("can_download") and not r.get("can_upload"))]
        self.cfg["pending"] = self.rows + retained

    def software_changes(self, up, down):
        # Package names are additive. Unchecking a name must never erase another
        # device's manifest, uninstall software or infer a local deletion.
        self.software_in, self.software_out = set(), set()
        if not (software_selected(up) or software_selected(down)):
            return
        item = read_item(self.home, INVENTORY) if software_selected(down) or "tools" in up else None
        if item is not None:
            self.local[INVENTORY] = item
        local = manifest(item, self.home)
        remote = set(self.cfg["remote_software"])
        if software_selected(up):
            source = local if "tools" in up else names(inventory(self.home, preview=True))
            self.software_out = selected_names(source, up) - remote
        self.software_in = selected_names(remote, down) - local
        for state, missing in [("upload", self.software_out), ("download", self.software_in)]:
            for key in sorted(missing):
                self.rows.append(dict(path=key, state=state, id=digest([key, state, self.head])[:24],
                                      can_upload=state == "upload", can_download=state == "download"))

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

    def pull(self, dry=False, preview=False, confirmation=None):
        self.fetch()
        self.compare(include_upload=dry)
        incoming = [r for r in self.rows if r["state"] == "download"]
        review = digest([self.cfg["remote"], self.head, self.cfg["download"], incoming,
                         fingerprint(self.local.get(INVENTORY))])[:24]
        if preview or confirmation is not None:
            applications, _, _ = audit.collect(self, "download")
            review = digest([review, applications])[:24]
        if preview:
            self.save()
            return dict(review=review, remote=self.cfg["remote"], rows=incoming,
                        groups=self.cfg["download"], devices=self.cfg["members"], applications=applications,
                        checks=audit.summarize(self, "download", applications)["checks"],
                        conflicts=sum(r["state"] in ("conflict", "removed_cloud") for r in self.rows))
        if confirmation is not None:
            require(confirmation == review, "下载范围或内容已变化，请重新预览")
        apply = {r["path"]: self.remote[r["path"]] for r in incoming
                 if not r["path"].startswith("package:")}
        if self.software_in:
            apply[INVENTORY] = merged_manifest(manifest(self.local.get(INVENTORY), self.home) | self.software_in)
        if not dry:
            self.write(apply)
            if apply:
                self.compare(include_upload=False)
            self.event("pull", len(incoming))
        else:
            self.save()
        return self.status()

    def resolve(self, row_id, choice):
        self.fetch()
        self.compare()
        row = next((r for r in self.rows if r["id"] == row_id), None)
        require(row, "冲突内容已变化，请刷新后重新选择")
        p = row["path"]
        require(not p.startswith("package:"), "请直接在同步范围中调整软件选择")
        if choice in ("cloud", "delete"):
            require(row["can_download"], "该项未开启下载，不修改本机文件")
        if choice == "local":
            require(row["can_upload"], "该项未开启上传，可选择跳过此版本")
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
            def exclude(scope):
                return [k for k in scope if k != group(p)
                        and not (k.startswith(("package:cask/", "package:formula/")) and
                                 (BUNDLE_GROUPS.get(k.split("/", 1)[1]) or
                                  settings_key(k.split("/", 1)[1])) == group(p))
                        and not (k.startswith("file:") and group(k[5:]) == group(p))]
            self.configure(upload=exclude(self.cfg["upload"]), download=exclude(self.cfg["download"]))
        else:
            raise Problem("选项无效")
        self.compare()
        self.event("resolve-" + choice, 1)
        return self.status()

    def publish(self, confirmation=None):
        self.fetch()
        self.compare(include_download=False)
        self.save()
        require(self.cfg["upload"], "请先选定上传范围")
        conflicts = [r for r in self.rows if r["can_upload"] and r["state"] in ("conflict", "removed_cloud", "download")]
        require(not conflicts, "远端有更新，请先拉取并处理待办，未推送")
        outgoing = [r for r in self.rows if r["state"] in ("upload", "removed_local")]
        applications, versions, proofs = audit.collect(self, "upload", check_login=True)
        changes = {k: v for k, v in versions.items() if self.doc.get("versions", {}).get(k) != v}
        identities = {k: v for k, v in proofs.items() if self.doc.get("account_checks", {}).get(k) != v}
        require(outgoing or changes or identities, "没有可上传的变更，可点「核验」检查实际内容")
        review = digest([self.cfg["remote"], self.head, self.cfg["upload"], outgoing,
                         self.cfg["members"], versions, proofs])[:24]
        if not confirmation:
            return dict(review=review, remote=self.cfg["remote"], rows=outgoing,
                        groups=self.cfg["upload"], devices=self.cfg["members"], applications=applications,
                        checks=audit.summarize(self, "upload", applications)["checks"])
        require(confirmation == review, "范围、设备或内容已变化，请重新预览")
        if changes:
            self.doc.setdefault("versions", {}).update(changes)
        if identities:
            self.doc.setdefault("account_checks", {}).update(identities)
        if self.software_out:
            remote = set(self.cfg["remote_software"]) | self.software_out
            self.remote[INVENTORY] = merged_manifest(remote)
        files = [r for r in outgoing if not r["path"].startswith("package:")]
        for r in files:
            p = r["path"]
            if p in self.local:
                self.remote[p] = self.local[p]
            else:
                self.remote.pop(p)
        self.head = self.vault.publish(self.head, self.doc)
        self.cfg["remote_versions"] = self.doc.get("versions", {})
        self.cfg["remote_software"] = sorted(manifest(self.remote.get(INVENTORY), self.home))
        self.cfg["remote_files"] = sorted(self.remote)
        self.cfg["known"] = sorted(set(group(k) for k in self.remote))
        for r in files:
            p = r["path"]
            self.base[p] = fingerprint(self.local.get(p))
        self.cfg["approved"] = list(self.cfg["upload"])
        self.cfg["pending"] = [r for r in self.cfg["pending"] if r not in outgoing]
        self.event("push", len(outgoing) + len(changes) + len(identities))
        return self.status()

    def verify(self, direction):
        require(direction in ("upload", "download"), "同步方向无效")
        self.fetch()
        self.compare(include_upload=direction == "upload", include_download=direction == "download")
        applications, _, _ = audit.collect(self, direction, check_login=True, verifying=True)
        result = audit.summarize(self, direction, applications)
        self.save()
        return result

    def install_version(self, key, version):
        self.fetch()
        require(key in software.selected_apps(self.cfg["download"]) or
                (key.startswith("package:") and key in self.cfg["download"]
                 and key in self.cfg["remote_software"]), "软件不在下载范围内")
        require(self.doc.get("versions", {}).get(key) == version, "版本已变化，请重新核验")
        return software.install_exact(self.home, key, version)
