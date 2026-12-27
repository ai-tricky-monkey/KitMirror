import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from kitmirror import github
from kitmirror.common import Problem, run, state_root
from kitmirror.engine import Engine
from kitmirror.tools import INVENTORY


class Directions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name).resolve()
        self.home = self.work / "Laptop A"
        self.second = self.work / "Desktop B"
        self.home.mkdir()
        self.second.mkdir()
        self.a = Engine(self.home, state_root(self.home))
        self.b = Engine(self.second, state_root(self.second))
        self.remote = str(self.work / "private.git")
        run(["git", "init", "--bare", "--quiet", self.remote])

    def put(self, home, path, data):
        p = home / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(data)
        return p

    def push(self, device):
        return device.publish(device.publish()["review"])

    def enroll(self):
        self.a.init(self.remote, offline=True)
        self.push(self.a)
        self.a.member(add=self.b.identity()["card"])
        self.b.init(self.remote, owner=self.a.identity()["card"], offline=True)

    def test_offline_saved_independent_scopes_and_join(self):
        def command(*args):
            return json.loads(subprocess.check_output([sys.executable, "-m", "kitmirror", *args],
                                                      env=dict(os.environ, HOME=str(self.home))))
        command("scope", "--upload", "skill:personal", "file:.codex/AGENTS.md", "--download", "gemini")
        self.assertEqual(command("status")["download"], ["gemini"])
        state = command("scope", "--download")
        self.assertEqual(state["download"], [])
        self.assertEqual(state["upload"], ["file:.codex/AGENTS.md", "skill:personal"])
        self.assertFalse(state["configured"])
        for p in ("state.json", "identity.agekey", "device", "cache.git"):
            self.assertFalse((self.a.root / p).exists())
        again = Engine(self.home, self.a.root)
        self.assertEqual(again.init(self.remote, offline=True)["upload"], state["upload"])
        self.assertEqual(again.status()["download"], [])

    def test_separate_files_and_stale_download(self):
        self.put(self.home, ".codex/AGENTS.md", "allowed")
        private = self.put(self.home, ".codex/config.toml", "excluded")
        self.a.configure(upload=["file:.codex/AGENTS.md"], download=["claude"])
        self.b.configure(upload=["claude"], download=["file:.codex/AGENTS.md"])
        self.enroll()
        paths = self.b.pull(preview=True)
        self.assertEqual([x["path"] for x in paths["rows"]], [".codex/AGENTS.md"])
        self.assertFalse((self.second / ".codex/AGENTS.md").exists())
        self.b.configure(download=[])
        with self.assertRaises(Problem):
            self.b.pull(confirmation=paths["review"])
        self.b.configure(download=["file:.codex/AGENTS.md"])
        self.put(self.home, ".codex/AGENTS.md", "newer")
        self.push(self.a)
        with self.assertRaises(Problem):
            self.b.pull(confirmation=paths["review"])
        self.b.pull(confirmation=self.b.pull(preview=True)["review"])
        self.assertEqual((self.second / ".codex/AGENTS.md").read_text(), "newer")
        self.assertFalse((self.second / ".codex/config.toml").exists())
        self.put(self.second, ".claude/settings.json", "b")
        self.put(self.second, ".codex/AGENTS.md", "do not send back")
        self.push(self.b)
        self.a.pull()
        self.assertEqual((self.home / ".claude/settings.json").read_text(), "b")
        self.assertEqual((self.home / ".codex/AGENTS.md").read_text(), "newer")
        self.assertEqual(private.read_text(), "excluded")

    def test_conflict_cannot_override_direction(self):
        self.put(self.home, ".claude/settings.json", "original")
        self.a.configure(upload=["claude"])
        self.b.configure(download=["claude"])
        self.enroll()
        mine = self.put(self.second, ".claude/settings.json", "my edit")
        conflict = self.b.pull()["pending"][0]
        self.assertEqual(conflict["state"], "conflict")
        self.assertFalse(conflict["can_upload"])
        with self.assertRaises(Problem):
            self.b.resolve(conflict["id"], "local")
        with self.assertRaises(Problem):
            self.b.publish()
        self.assertEqual(mine.read_text(), "my edit")
        self.b.resolve(conflict["id"], "cloud")
        self.b.configure(upload=["claude"])
        mine.write_text("changed")
        self.push(self.b)
        self.a.pull()
        self.assertEqual((self.home / ".claude/settings.json").read_text(), "original")
        with self.assertRaises(Problem):
            self.a.publish()
        row = self.a.status()["pending"][0]
        with self.assertRaises(Problem):
            self.a.resolve(row["id"], "cloud")
        self.a.resolve(row["id"], "local")
        self.push(self.a)
        self.b.pull()
        self.assertEqual(mine.read_text(), "original")

    def test_unselected_direction_cannot_read_or_block(self):
        self.put(self.home, ".codex/AGENTS.md", "rules")
        self.a.configure(upload=["file:.codex/AGENTS.md"], download=["file:.claude/settings.json"])
        self.b.configure(upload=["file:.claude/settings.json"], download=["file:.codex/AGENTS.md"])
        bad = self.put(self.home, ".claude/settings.json", "x")
        bad.write_bytes(b"\x00")
        self.put(self.second, ".claude/settings.json", "x").write_bytes(b"\x00")
        self.enroll()
        self.b.pull()
        self.assertEqual((self.second / ".codex/AGENTS.md").read_text(), "rules")

    @patch("kitmirror.engine.inventory")
    def test_package_subset_preserves_unselected_names_and_does_not_install(self, live):
        live.return_value = {"formula": ["example", "other"], "codex": ["demo/first", "demo/hidden"]}
        self.a.configure(upload=["package:formula/example", "package:codex/demo/first"])
        self.b.configure(download=["package:formula/example"])
        self.enroll()
        self.assertFalse((self.home / INVENTORY).exists())
        live.reset_mock()
        stored = self.put(self.second, INVENTORY, '{"formula":["local"]}')
        plan = self.b.pull(preview=True)
        self.assertEqual([r["path"] for r in plan["rows"]], ["package:formula/example"])
        self.assertEqual(json.loads(stored.read_text()), {"formula": ["local"]})
        self.b.pull(confirmation=plan["review"])
        live.assert_not_called()
        self.assertEqual(json.loads(stored.read_text())["formula"], ["example", "local"])
        self.assertEqual(json.loads(stored.read_text())["codex"], [])
        self.assertEqual(self.b.status()["remote_software"], ["package:codex/demo/first", "package:formula/example"])
        self.a.configure(upload=["package:formula/other"])
        self.push(self.a)
        self.b.pull()
        self.assertEqual(self.b.status()["remote_software"],
                         ["package:codex/demo/first", "package:formula/example", "package:formula/other"])
        self.assertEqual(json.loads(stored.read_text())["formula"], ["example", "local"])

    def test_legacy_scope_and_invalid_keys(self):
        self.a.configure(groups=["codex", "claude"])
        self.a.init(self.remote, offline=True)
        self.a.cfg.pop("upload")
        self.a.cfg.pop("download")
        self.a.save()
        old = Engine(self.home, self.a.root)
        self.assertEqual(old.status()["download"], ["claude", "codex"])
        self.assertEqual(old.status()["upload"], ["claude", "codex"])
        for k in ["file:.ssh/config", "package:unknown/one", "package:codex/../demo", "package:cask/--bad"]:
            with self.assertRaises(Problem):
                old.configure(upload=[k])
        self.assertEqual(old.status()["upload"], ["claude", "codex"])


class GitHubLogin(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.user = dict(login="demo", id=42)

    @patch("kitmirror.github.api")
    def test_private_selection_and_identity_change(self, api):
        repo = dict(full_name="demo/test", private=True)
        pages = [[dict(repo, private=False), dict(repo, fork=True), dict(repo, archived=True),
                  dict(repo, disabled=True)], [dict(repo, full_name="demo/safe")]]
        api.side_effect = [self.user, pages, self.user]
        self.assertEqual(github.repositories(self.root, "app")["repositories"], ["demo/safe"])
        api.side_effect = [self.user, pages, dict(login="other", id=43)]
        with self.assertRaises(Problem):
            github.repositories(self.root, "app")

    @patch("kitmirror.github.api")
    def test_explicit_create_empty_private_and_pin_login(self, api):
        api.side_effect = [self.user, dict(owner=self.user, full_name="demo/Vault", private=True)]
        self.assertEqual(github.create(self.root, "app", 42, "Vault")["created"], "demo/Vault")
        body = json.loads(api.call_args.kwargs["body"])
        self.assertEqual(body, dict(name="Vault", private=True, auto_init=False))
        api.reset_mock()
        api.side_effect = [self.user]
        with self.assertRaises(Problem):
            github.create(self.root, "app", 43, "Vault")
        self.assertEqual(api.call_count, 1)
        with self.assertRaises(Problem):
            github.create(self.root, "app", 42, "../invalid")

    def test_isolated_login(self):
        env = github.environment(self.root, "app", {"GITHUB_TOKEN": "example", "GH_TOKEN": "example"})
        self.assertNotIn("GH_TOKEN", env)
        self.assertNotIn("GITHUB_TOKEN", env)
        self.assertEqual(Path(env["GH_CONFIG_DIR"]), self.root / "github")
        self.assertEqual((self.root / "github").stat().st_mode & 0o077, 0)
