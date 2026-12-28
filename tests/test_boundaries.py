import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from kitmirror.catalog import paths, scan
from kitmirror.cli import dispatch, parser
from kitmirror.common import Problem
from kitmirror.engine import Engine
from kitmirror.software import cli_version, login_info
from kitmirror.tools import inventory, packages


class Boundaries(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()

    def test_version_inventory_is_read_only_and_independent_of_auth(self):
        engine = Engine(self.home, self.home / ".kitmirror")
        base = {"formula": ["demo"], "cask": []}
        with patch("kitmirror.cli.inventory", return_value=base) as inventory_call, \
             patch("kitmirror.software.cli_version", return_value="2.3.1") as cli_version, \
             patch("kitmirror.software.desktop_version", side_effect=lambda _, k: "0.4.0" if k == "peaceclaude" else ""), \
             patch("kitmirror.software.login_info", side_effect=AssertionError("login probe")), \
             patch("kitmirror.github.api", side_effect=AssertionError("remote call")):
            self.assertEqual(dispatch(engine, parser().parse_args(["inventory-preview"])), base)
            cli_version.assert_not_called()
            preview = dispatch(engine, parser().parse_args(["inventory-preview", "--versions"]))
            self.assertEqual(preview["packages"], base)
            self.assertEqual(preview["versions"], {"claude": "2.3.1", "gemini": "2.3.1",
                                                   "codex": "2.3.1", "peaceclaude": "0.4.0"})
            inventory_call.assert_called_with(self.home, preview=True)
            self.assertFalse(engine.root.exists())

    def test_user_cli_precedes_system_namesake_for_versions_auth_and_plugins(self):
        for folder, version in (("system", "0.0.1"), (".nvm/versions/node/v9.2.1/bin", "1.0.0"),
                                (".nvm/versions/node/v22.0.1/bin", "1.2.0"), (".local/bin", "2.3.1")):
            name = "codex" if folder in ("system", ".local/bin") else "gemini"
            executable = self.home / folder / name
            executable.parent.mkdir(parents=True)
            executable.write_text("#!/bin/sh\nprintf '%s\\n' '" + version + "'\n")
            executable.chmod(0o700)
        with patch.dict(os.environ, PATH=str(self.home / "system")):
            self.assertEqual(cli_version(self.home, "codex"), "2.3.1")
            self.assertEqual(cli_version(self.home, "gemini"), "1.2.0")
            with patch("kitmirror.software.run", return_value=b"") as auth:
                login_info(self.home, "codex", "demo")
            p = self.home / ".config/kitmirror/tools.json"
            p.parent.mkdir(parents=True)
            p.write_text(json.dumps({"codex": ["market/demo"]}))
            with patch("kitmirror.tools.run") as install:
                packages(self.home, "codex", "market/demo")
            for invocation in (auth, install):
                self.assertEqual(invocation.call_args.kwargs["env"]["PATH"].split(os.pathsep)[0],
                                 str(self.home / ".local/bin"))
            self.assertEqual(os.environ["PATH"], str(self.home / "system"))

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
