import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from kitmirror.catalog import paths, scan
from kitmirror.common import Problem
from kitmirror.tools import inventory, packages


class Boundaries(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()

    def test_account_preview_never_opens_file(self):
        p = self.home / ".agents/.account.yaml"
        p.parent.mkdir()
        p.write_text("fixture: not-a-real-account")
        with patch("os.open", side_effect=AssertionError("opened a file")), \
                patch("pathlib.Path.open", side_effect=AssertionError("opened a file")):
            self.assertEqual(paths(self.home, ["accounts"]), [".agents/.account.yaml"])
        self.assertEqual(paths(self.home, []), [])

    def test_command_line_preview_without_pairing(self):
        p = self.home / ".agents/.account.yaml"
        p.parent.mkdir()
        p.write_text("fixture: private-data-placeholder")
        result = subprocess.run([sys.executable, "-m", "kitmirror", "inspect", "accounts"],
                                capture_output=True, env=dict(os.environ, HOME=str(self.home)), check=True)
        self.assertNotIn(b"private-data-placeholder", result.stdout + result.stderr)
        self.assertEqual(json.loads(result.stdout)["paths"], [".agents/.account.yaml"])
        self.assertFalse((self.home / ".kitmirror/state.json").exists())
        self.assertFalse((self.home / ".kitmirror/identity.agekey").exists())

    def test_inventory_preview_is_ephemeral(self):
        with patch("kitmirror.tools.shutil.which", return_value="/opt/example/brew"), patch("kitmirror.tools.run", side_effect=[b"sample-cli\n", b"sample-app\n"]):
            plan = inventory(self.home, preview=True)
        self.assertEqual(plan["formula"], ["sample-cli"])
        self.assertFalse((self.home / ".config").exists())

    def test_only_known_software_from_named_marketplace(self):
        p = self.home / ".config/kitmirror/tools.json"
        p.parent.mkdir(parents=True)
        p.write_text(json.dumps({"codex": ["market/demo", "../demo", "a/b/c"],
                                 "cask": ["--help"], "formula": ["other"]}))
        with patch("kitmirror.tools.run") as call:
            for kind, name in [("cask", "--help"), ("codex", "../demo"), ("codex", "a/b/c"),
                               ("formula", "missing"), ("gemini", "script")]:
                with self.assertRaises(Problem):
                    packages(self.home, kind, name)
            call.assert_not_called()
            packages(self.home, "codex", "market/demo")
            self.assertEqual(call.call_args[0][0], ["codex", "plugin", "add", "demo@market"])

    def test_profile_and_nested_skill_limits(self):
        p = self.home / ".config/kitmirror/profiles/sample"
        p.mkdir(parents=True)
        (p / "settings.toml").write_text("mode = 'fixture'")
        (p / "session.sqlite").write_text("fixture")
        d = self.home / ".agents/skills/sample"
        d.mkdir(parents=True)
        (d / "SKILL.md").write_text("a")
        (d / ".env").write_text("example")
        (d / "node_modules").mkdir()
        (d / "node_modules/p.js").write_text("example")
        self.assertEqual(sorted(scan(self.home, ["profile:sample", "skill:sample"])),
                         [".agents/skills/sample/SKILL.md", ".config/kitmirror/profiles/sample/settings.toml"])
