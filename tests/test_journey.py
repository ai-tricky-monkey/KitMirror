"""Two non-offline enrollments. Only GitHub transport and software probes are replaced."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from kitmirror.common import Problem, run, state_root
from kitmirror.cli import dispatch, parser
from kitmirror.engine import Engine
from kitmirror.github import create, repositories
from kitmirror.scope import validate_scope
from kitmirror.software import brew_install


class Journey(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name).resolve()
        self.vault = str(self.folder / "test.git")
        run(["git", "init", "--bare", "--quiet", self.vault])
        self.repo = {"id": 500, "private": True, "full_name": "example/demo", "fork": False,
                     "archived": False, "owner": {"login": "example", "id": 8}}
        self.user = self.repo["owner"]
        self.a, self.b = [self.machine(k) for k in ("Laptop A", "Workstation B")]
        self.seen = []
        self.versions = {self.a.home: {"claude": "2.1.3"}, self.b.home: {"claude": "2.0.1"}}

    def machine(self, name):
        home = self.folder / name
        home.mkdir()
        return Engine(home, state_root(home))

    def fake_api(self, env, path, *args, **kwargs):
        self.seen.append(path)
        if path == "user":
            return self.user
        if path.startswith("user/repos?"):
            return [[self.repo]]
        self.assertEqual(path, "user/repos")
        self.assertEqual(json.loads(kwargs["body"]), {"name": "demo", "private": True, "auto_init": False})
        return self.repo

    def local_transport(self, args, *more, **kwargs):
        if args[0] == "gh":
            self.assertEqual(args[-1], "repos/example/demo")
            return json.dumps(self.repo).encode()
        if args[0] == "git":
            args = ["protocol.file.allow=always" if str(x) == "protocol.https.allow=always" else
                    self.vault if x == "https://github.com/example/demo.git" else x for x in args]
            self.assertFalse(any(str(arg).startswith("https:") for arg in args))
        return run(args, *more, **kwargs)

    def test_first_setup_to_paired_restore_and_recheck(self):
        with patch("kitmirror.github.api", side_effect=self.fake_api), \
             patch("kitmirror.vault.run", side_effect=self.local_transport), \
             patch("kitmirror.software.probes", side_effect=lambda home, *_: self.versions[home]), \
             patch("kitmirror.software.login_info", return_value=("signed_in", "b" * 64)):
            scope = ["claude", "skill:demo"]
            src = self.a.home / ".claude/settings.json"
            src.parent.mkdir()
            src.write_text(json.dumps({"editor": str(self.a.home / "bin/demo")}))
            skill = self.a.home / ".agents/skills/demo/SKILL.md"
            skill.parent.mkdir(parents=True)
            skill.write_text("# Demo")
            self.a.configure(upload=scope, download=[])
            self.assertEqual(create(self.a.root, "app", 8, "demo")["created"], "example/demo")
            self.a.init("example/demo", source="app", uid=8)
            self.a.configure(accounts=True)
            preview = self.a.publish()
            self.assertEqual(len(preview["rows"]), 2)
            self.assertEqual(run(["git", "--git-dir", self.vault, "branch", "--list"]), b"")
            self.a.publish(preview["review"])
            self.assertTrue(self.a.verify("upload")["complete"])
            self.assertEqual(repositories(self.b.root, "app")["repositories"], ["example/demo"])
            b_card = self.b.identity()["card"]
            a_card = self.a.identity()["card"]
            with self.assertRaises(Problem):
                self.b.init("example/demo", a_card, source="app", uid=8)
            self.assertFalse(self.b.file.exists())
            self.a.member(add=b_card)
            state = self.b.init("example/demo", a_card, source="app", uid=8)
            self.assertEqual(set(state["known"]), set(scope))
            self.assertEqual(next(c["count"] for c in state["catalog"] if c["id"] == "skill:demo"), 0)
            self.assertNotEqual(state["id"], self.a.status()["id"])
            self.b.configure(download=scope, upload=[], accounts=True)
            plan = self.b.pull(preview=True)
            self.assertEqual(plan["applications"][0]["state"], "upgrade")
            restored = self.b.pull(confirmation=plan["review"])
            self.assertGreater(next(c["count"] for c in restored["catalog"] if c["id"] == "skill:demo"), 0)
            final = self.b.verify("download")
            self.assertFalse(final["complete"])
            self.assertEqual(json.loads((self.b.home / ".claude/settings.json").read_text())["editor"],
                             str(self.b.home / "bin/demo"))
            self.assertEqual((self.b.home / ".agents/skills/demo/SKILL.md").read_text(), "# Demo")
            self.versions[self.b.home] = {"claude": "2.1.3"}
            self.assertTrue(self.b.verify("download")["complete"])
            self.assertEqual(run(["git", "--git-dir", self.vault, "ls-tree", "--name-only", "main"]), b"vault.age\n")
            self.user = {"login": "someone-else", "id": 9}
            with self.assertRaises(Problem):
                self.b.pull()

    def test_related_config_and_explicit_file_subset(self):
        key = "package:cask/claude"
        self.assertEqual(validate_scope([key]), ["claude", key])
        selected = ["file:.claude/CLAUDE.md", key]
        self.assertEqual(validate_scope(selected), selected)
        self.assertEqual(validate_scope(["package:cask/peaceclaude"]),
                         ["package:cask/peaceclaude", "peaceclaude"])

    def test_homebrew_rejects_unavailable_version_before_install(self):
        with patch("kitmirror.software.brew_versions", return_value={}), \
             patch("kitmirror.software.run", return_value=b'{"casks":[{"version":"2.0.0"}]}') as brew:
            with self.assertRaises(Problem):
                brew_install(self.a.home, "package:cask/demo", "1.0.0")
            self.assertEqual(brew.call_count, 1)
            self.assertEqual(brew.call_args.args[0][1], "info")

    def test_legacy_install_does_not_ignore_pinned_cloud_version(self):
        self.a.cfg = {"remote_software": ["package:formula/demo"]}
        with patch("kitmirror.cli.packages") as install, self.assertRaises(Problem):
            dispatch(self.a, parser().parse_args(["install", "formula", "demo"]))
        install.assert_not_called()
