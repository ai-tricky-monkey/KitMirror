"""The local picker must remain useful while another command owns the vault."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from kitmirror.common import Problem, exclusive, state_root
from kitmirror.tools import preview_stages


class LocalInventoryStream(unittest.TestCase):
    def setUp(self):
        sandbox = tempfile.TemporaryDirectory()
        self.addCleanup(sandbox.cleanup)
        self.home = Path(sandbox.name)

    def read_stages(self):
        result = subprocess.run(
            [sys.executable, "-B", "-m", "kitmirror", "inventory-preview", "--stream"],
            env=dict(os.environ, HOME=str(self.home), PATH=str(self.home / "bin")),
            capture_output=True, check=True, timeout=10,
        )
        self.assertEqual(result.stderr, b"")
        entries = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual([e["stage"] for e in entries], ["apps", "plugins", "brew", "claude", "codex", "gemini"])
        return entries

    def test_no_state_directory_or_inventory_created(self):
        self.read_stages()
        self.assertFalse((self.home / ".kitmirror").exists())
        self.assertFalse((self.home / ".config").exists())

    def test_picker_can_read_during_an_exclusive_operation(self):
        (self.home / ".claude/plugins/cache/example/test").mkdir(parents=True)
        root = state_root(self.home)
        marker = root / "state.json"
        marker.write_text("untouched")
        with exclusive(root):
            entries = self.read_stages()
        self.assertEqual(entries[1]["packages"]["claude"], ["example/test"])
        self.assertEqual(marker.read_text(), "untouched")

    def test_partial_results_precede_slow_sources_and_survive_failure(self):
        with patch("kitmirror.tools.brew_names", side_effect=Problem("do not echo this")) as brew, \
                patch("kitmirror.software.cli_version", return_value="2.4.6") as cli:
            scan = preview_stages(self.home)
            self.assertEqual(next(scan)["stage"], "apps")
            self.assertEqual(next(scan)["stage"], "plugins")
            brew.assert_not_called()
            cli.assert_not_called()
            self.assertEqual(next(scan), {"stage": "brew", "unavailable": True})
            self.assertEqual([stage["versions"] for stage in scan],
                             [{"claude": "2.4.6"}, {"codex": "2.4.6"}, {"gemini": "2.4.6"}])

    def test_unreadable_plugins_do_not_hide_package_names(self):
        with patch("kitmirror.tools.plugin_names", side_effect=OSError("sensitive path")), \
                patch("kitmirror.tools.brew_names", return_value={"formula": ["git"]}):
            events = list(preview_stages(self.home))
        self.assertEqual(events[1], {"stage": "plugins", "unavailable": True})
        self.assertEqual(events[2]["packages"]["formula"], ["git"])
        self.assertNotIn("sensitive path", json.dumps(events))
