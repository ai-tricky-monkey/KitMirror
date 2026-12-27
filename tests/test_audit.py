import json
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

from kitmirror.catalog import validate
from kitmirror.common import Problem, run, state_root
from kitmirror.engine import Engine
from kitmirror.portable import PEACE
from kitmirror.review import preview_file
from kitmirror.software import desktop_version, install_exact, login_info, validate_environment


class Audit(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        folder = Path(temp.name).resolve()
        self.remote = str(folder / "origin.git")
        run(["git", "init", "--bare", "--quiet", self.remote])
        self.home, self.other = folder / "A", folder / "B"
        self.home.mkdir()
        self.other.mkdir()
        self.a = Engine(self.home, state_root(self.home))
        self.b = Engine(self.other, state_root(self.other))
        self.a.init(self.remote, offline=True)

    def put(self, home, path, data):
        file = home / path
        file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        file.write_text(data)
        return file

    def connect(self, selector):
        self.a.configure(upload=selector)
        self.a.publish(self.a.publish()["review"])
        self.a.member(add=self.b.identity()["card"])
        self.b.init(self.remote, owner=self.a.identity()["card"], offline=True)
        self.b.configure(download=selector)

    def test_peace_projection_keeps_each_devices_proxy_and_credentials(self):
        a = dict(appearance=dict(theme_mode="dark", ui_font_size=14),
                 upstream={"password": "never-share"}, active_profile="locala", listen=dict(port=56))
        b = dict(upstream={"password": "keep-b"}, active_profile="localb")
        self.put(self.home, PEACE, json.dumps(a))
        local = self.put(self.other, PEACE, json.dumps(b))
        extra = ".peaceclaude/profiles/demo/claude-config/settings.json"
        self.put(self.home, extra, '{"model":"sample"}')
        self.put(self.home, ".peaceclaude/profiles/demo/profile.json", '{"note":"device-only"}')
        self.connect(["peaceclaude"])
        self.b.pull()
        self.assertNotIn("never-share", json.dumps(self.b.doc))
        self.assertNotIn("device-only", json.dumps(self.b.doc))
        self.assertTrue((self.other / extra).is_file())
        if self.b.cfg["pending"]:
            self.b.resolve(self.b.cfg["pending"][0]["id"], "cloud")
        self.assertEqual(json.loads(local.read_text()), {**b, "appearance": a["appearance"]})
        self.assertEqual(self.b.verify("download")["checks"][0]["matched"], 2)
        self.assertFalse(self.b.verify("download")["complete"])  # no version or sign-in evidence
        with self.assertRaises(Problem):
            validate(self.home, {PEACE: {"parts": [json.dumps(a)], "exec": False}})

    @patch("kitmirror.software.probes")
    def test_missing_then_install_then_config_drift(self, probes):
        self.put(self.home, ".codex/config.toml", "language = 'sample'")
        probes.side_effect = lambda home, *_: {"codex": "3.2.1"} if home == self.home else {}
        self.connect(["codex"])
        plan = self.b.pull(preview=True)
        codex = next(x for x in plan["applications"] if x["key"] == "codex")
        self.assertEqual((codex["state"], codex["remote"]), ("missing", "3.2.1"))
        self.assertFalse((self.other / ".codex/config.toml").exists())
        probes.side_effect = None
        probes.return_value = {"codex": "3.1.0"}
        with self.assertRaises(Problem):
            self.b.pull(confirmation=plan["review"])
        plan = self.b.pull(preview=True)
        self.assertEqual(plan["applications"][0]["state"], "upgrade")
        self.b.pull(confirmation=plan["review"])
        self.assertFalse(self.b.verify("download")["complete"])
        probes.return_value = {"codex": "3.2.1"}
        self.assertEqual(self.b.verify("download")["checks"][0]["matched"], 1)
        self.assertFalse(self.b.verify("download")["complete"])  # manual login
        self.put(self.other, ".codex/config.toml", "edited")
        result = self.b.verify("download")
        self.assertEqual(result["checks"][0]["matched"], 0)
        self.assertFalse(result["complete"])

    @patch("kitmirror.software.probes", return_value={"claude": "1.0.1"})
    @patch("kitmirror.software.login_info")
    def test_matching_versions_do_not_override_account_mismatch(self, login, probes):
        login.return_value = ("signed_in", "a" * 64)
        self.a.configure(accounts=True)
        self.put(self.home, ".claude/settings.json", "{}")
        self.connect(["claude"])
        self.b.configure(accounts=True)
        self.b.pull()
        self.assertTrue(self.b.verify("download")["complete"])
        login.return_value = ("signed_in", "b" * 64)
        self.assertFalse(self.b.verify("download")["complete"])
        self.assertEqual(self.b.verify("download")["applications"][0]["account"], "mismatch")
        upload = self.a.verify("upload")
        self.assertEqual(upload["applications"][0]["account"], "mismatch")
        self.assertFalse(upload["complete"])

    def test_explicit_missing_file_blocks_green_and_excluded_content_is_not_read(self):
        present = ".agents/memory/global-rules.md"
        missing = ".agents/mcp/mcp.json"
        self.put(self.home, present, "Example")
        self.connect(["file:" + present, "file:" + missing])
        self.b.pull()
        for machine, direction in ((self.a, "upload"), (self.b, "download")):
            check = machine.verify(direction)
            self.assertFalse(check["complete"])
            row = check["checks"][0]
            self.assertEqual((row["matched"], row["total"]), (1, 2))
            self.assertIn({"path": missing, "state": "missing"}, row["items"])
        self.a.configure(upload=["file:" + present])
        self.put(self.home, missing, "do not copy")
        check = self.a.verify("upload")
        self.assertTrue(check["complete"])
        self.assertIn({"path": missing, "state": "excluded"}, check["checks"][0]["items"])
        self.assertNotIn("do not copy", json.dumps(check))
        self.assertNotIn(missing, self.a.doc["files"])

    def test_unrelated_parent_link_does_not_break_catalog_or_authorize_scanning(self):
        self.put(self.other, "settings.json", '{"ui":"dark"}')
        (self.home / ".claude").symlink_to(self.other, target_is_directory=True)
        (self.home / ".peaceclaude").symlink_to(self.other, target_is_directory=True)
        self.put(self.home, ".codex/config.toml", "model = 'example'")
        state = self.a.status()
        self.assertNotIn(".claude/settings.json", state["local_files"])
        self.assertIn(".codex/config.toml", state["local_files"])
        self.a.configure(upload=["claude"])
        with self.assertRaises(Problem):
            self.a.publish()

    @patch("kitmirror.software.probes", return_value={"claude": "2.1.0"})
    def test_version_alone_is_not_a_restored_configuration(self, probes):
        self.a.configure(upload=["claude"])
        preview = self.a.publish()
        self.assertEqual(preview["checks"][0]["total"], 0)
        self.assertEqual(preview["rows"], [])
        self.a.publish(preview["review"])
        result = self.a.verify("upload")
        self.assertEqual(result["applications"][0]["state"], "equal")
        self.assertFalse(result["complete"])

    @patch("kitmirror.engine.inventory", return_value={"formula": ["sample"]})
    def test_software_includes_recognized_config_but_not_arbitrary_data(self, packages):
        file = ".config/sample/settings.json"
        self.put(self.home, file, '{"ui":"dark"}')
        self.put(self.home, ".config/sample/auth.json", "never")
        self.connect(["package:formula/sample"])
        self.b.pull()
        self.assertEqual((self.other / file).read_text(), '{"ui":"dark"}')
        self.assertFalse((self.other / ".config/sample/auth.json").exists())
        self.assertFalse(self.b.verify("download")["complete"])  # no version evidence

    def test_review_hides_secrets_and_refuses_unmanaged_paths(self):
        path = ".claude/settings.json"
        self.put(self.home, path, '{"model":"sample","env":{"KEY":"hidden"},"apiKey":"hidden"}')
        content = preview_file(self.a, path)["content"]
        self.assertIn("sample", content)
        self.assertNotIn("hidden", content)
        for name in (".zshrc", ".agents/.account.yaml", "../invalid", ".ssh/config"):
            with self.assertRaises(Problem):
                preview_file(self.a, name)

    def test_desktop_bundle_identity_and_install_allowlist(self):
        path = self.home / "Claude.app/Contents/Info.plist"
        path.parent.mkdir(parents=True)
        path.write_bytes(plistlib.dumps(dict(CFBundleIdentifier="invalid", CFBundleShortVersionString="1.0.0")))
        self.assertEqual(desktop_version(self.home, "claude-desktop", [self.home]), "")
        path.write_bytes(plistlib.dumps(dict(CFBundleIdentifier="com.anthropic.claudefordesktop",
                                              CFBundleShortVersionString="2.0.0")))
        self.assertEqual(desktop_version(self.home, "claude-desktop", [self.home]), "2.0.0")
        with patch("kitmirror.software.run") as call:
            for name, version in [("unknown", "1.0.0"), ("claude", "latest"), ("codex", "--help")]:
                with self.assertRaises(Problem):
                    install_exact(self.home, name, version)
            call.assert_not_called()
            with self.assertRaises(Problem):
                validate_environment({"versions": {"codex": "1.2.3;bad"}})
        with patch("kitmirror.software.run", return_value=b'[{"active":true,"has_desktop_auth":true,"account":{"account_uuid":"test-identity"}}]'):
            state, mark = login_info(self.home, "peaceclaude", "example")
            self.assertEqual(state, "signed_in")
            self.assertEqual(len(mark), 64)
            self.assertNotIn("test-identity", mark)
