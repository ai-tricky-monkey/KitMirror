import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from kitmirror.catalog import read_item, scan, validate
from kitmirror.common import Problem, exclusive, run, state_root
from kitmirror.engine import Engine
from kitmirror.vault import Keys, Vault


class Sync(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name).resolve()
        self.remote = self.work / "vault.git"
        run(["git", "init", "--bare", "--quiet", self.remote])
        self.a, self.b = self.machine("Alex Test"), self.machine("Sam")
        self.a.init(str(self.remote), offline=True)
        self.path = ".claude/settings.json"

    def machine(self, name):
        home = self.work / name
        home.mkdir()
        return Engine(home, state_root(home))

    def put(self, engine, text, name=None):
        p = engine.home / (name or self.path)
        p.parent.mkdir(exist_ok=True, parents=True)
        p.write_text(text)
        return p

    def git(self, *args):
        return run(["git", "--git-dir", self.remote, *args])

    def publish(self, device):
        preview = device.publish()
        device.publish(preview["review"])

    def connect(self, groups=("claude",)):
        self.a.configure(groups)
        self.publish(self.a)
        self.b.init(str(self.remote), owner=self.a.identity()["card"], offline=True)
        self.b.configure(groups)
        with self.assertRaises(Problem):
            self.b.pull()
        self.a.member(add=self.b.identity()["card"])
        self.b.pull()

    def test_two_homes_and_revocation(self):
        marker = "example-value-for-test-only"
        self.put(self.a, json.dumps({"bin": str(self.a.home) + "/bin", "value": marker}))
        src = ".agents/skills/demo/SKILL.md"
        self.put(self.a, "demo", src)
        link = self.a.home / ".codex/skills/demo"
        link.parent.mkdir(parents=True)
        link.symlink_to((self.a.home / src).parent)
        self.put(self.a, "not-selected", ".agents/.account.yaml")
        self.connect(["claude", "skill:demo"])
        self.assertEqual(json.loads((self.b.home / self.path).read_text())["bin"], str(self.b.home) + "/bin")
        target = self.b.home / ".codex/skills/demo"
        self.assertFalse(os.path.isabs(os.readlink(target)))
        self.assertEqual((target / "SKILL.md").read_text(), "demo")
        self.assertFalse((self.b.home / ".agents/.account.yaml").exists())
        self.assertEqual(self.b.pull()["pending"], [])
        self.assertEqual(self.git("ls-tree", "--name-only", "main"), b"vault.age\n")
        for oid in self.git("rev-list", "--objects", "--all").splitlines():
            data = self.git("cat-file", "-p", oid.split()[0].decode())
            for private in (marker, str(self.a.home), "settings.json", "SKILL.md"):
                self.assertNotIn(private.encode(), data)
        self.a.member(remove=self.b.identity()["id"])
        with self.assertRaises(Problem):
            self.b.pull()

    def test_preview_never_publishes_and_content_is_bound(self):
        self.put(self.a, "one")
        self.a.configure(["claude"])
        receipt = self.a.publish()
        self.assertFalse(self.git("branch", "--list"))
        self.put(self.a, "two")
        with self.assertRaises(Problem):
            self.a.publish(receipt["review"])
        self.assertFalse(self.git("branch", "--list"))
        self.publish(self.a)
        self.assertEqual(self.git("rev-list", "--count", "main").strip(), b"1")

    def test_same_file_conflict_and_unrelated_changes(self):
        self.put(self.a, "base")
        self.connect()
        self.put(self.b, "my edit")
        stale = self.b.publish()["review"]
        self.put(self.a, "cloud edit")
        self.put(self.a, "other change", ".claude/CLAUDE.md")
        self.publish(self.a)
        with self.assertRaises(Problem):
            self.b.publish(stale)
        conflict = self.b.pull()["pending"][0]
        self.assertEqual(conflict["state"], "conflict")
        self.assertEqual((self.b.home / self.path).read_text(), "my edit")
        self.assertEqual((self.b.home / ".claude/CLAUDE.md").read_text(), "other change")
        self.b.resolve(conflict["id"], "skip")
        self.assertEqual(self.b.pull()["pending"][0]["state"], "skipped")
        self.put(self.b, "merged here")
        with self.assertRaises(Problem):
            self.b.resolve(conflict["id"], "cloud")
        row = self.b.pull()["pending"][0]
        self.b.resolve(row["id"], "local")
        self.publish(self.b)
        self.a.pull()
        self.assertEqual((self.a.home / self.path).read_text(), "merged here")
        self.a.restore()
        self.assertEqual((self.a.home / self.path).read_text(), "cloud edit")

    def test_deletion_requires_local_decision(self):
        self.put(self.a, "base")
        self.connect()
        (self.a.home / self.path).unlink()
        preview = self.a.publish()
        self.assertEqual(preview["rows"][0]["state"], "removed_local")
        self.a.publish(preview["review"])
        row = self.b.pull()["pending"][0]
        self.assertEqual(row["state"], "removed_cloud")
        self.assertTrue((self.b.home / self.path).exists())
        self.b.resolve(row["id"], "delete")
        self.assertFalse((self.b.home / self.path).exists())

    def test_refuses_escaping_paths_and_links(self):
        for p in ("../x", "/absolute", ".ssh/config", ".agents/skills/x/../p.md",
                  ".agents/skills/x/.git/hook.sh", ".agents/skills/x/auth.json",
                  ".codex/skills/x/.env"):
            with self.assertRaises(Problem):
                validate(self.a.home, {p: dict(parts=["bad"], exec=False)})
        (self.a.home / ".claude").symlink_to(self.b.home)
        with self.assertRaises(Problem):
            scan(self.a.home, ["claude"])

    def test_changed_remote_cannot_be_overwritten(self):
        self.put(self.a, "before")
        self.connect()
        self.b.fetch()
        stale = self.b.head
        self.put(self.a, "winner")
        self.publish(self.a)
        with self.assertRaises(Problem):
            self.b.vault.publish(stale, self.b.doc)
        self.assertEqual(self.git("rev-parse", "main").decode().strip(), self.a.head)

    def test_tamper_and_non_owner(self):
        self.put(self.a, "ready")
        self.connect()
        with self.assertRaises(Problem):
            self.b.member(add=self.machine("other").identity()["card"])
        self.a.fetch()
        doc = self.a.doc
        doc.update(parent=self.a.head, signature="invalid")
        blob = self.a.keys.seal(doc, doc["members"])
        self.a.vault.commit(blob, b"vault.age", "refs/heads/main", self.a.head, "Bad signature")
        with self.assertRaises(Problem):
            self.b.pull()

    def test_vault_must_be_private(self):
        client = Vault(self.a.home, self.a.root, {"remote": "demo/repo"}, Keys(self.a.root))
        with patch("kitmirror.vault.run", return_value=b'{"private":false}'), self.assertRaises(Problem):
            client.privacy()

    def test_event_separation_and_exclusion(self):
        self.put(self.a, "base")
        self.a.configure(["claude"], events=True)
        self.publish(self.a)
        self.a.pull()
        self.assertEqual(self.git("rev-list", "--count", "main").strip(), b"1")
        event = "events/" + self.a.identity()["id"]
        self.assertEqual(self.git("rev-list", "--count", event).strip(), b"2")
        self.assertNotIn(b"claude", self.git("show", event + ":event.age"))

    def test_lock(self):
        with exclusive(self.a.root):
            with self.assertRaises(Problem), exclusive(self.a.root):
                self.fail("concurrent write")


if __name__ == "__main__":
    unittest.main()
