"""Build the Mac screenshot fixture from a real encrypted, isolated two-device exchange."""
import json
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

from kitmirror.common import run, state_root
from kitmirror.engine import Engine


def fixture(folder):
    remote = str(folder / "vault.git")
    run(["git", "init", "--bare", "--quiet", remote])
    source, dest = folder / "source", folder / "receiver"
    source.mkdir()
    dest.mkdir()
    a = Engine(source, state_root(source))
    b = Engine(dest, state_root(dest))
    files = {".codex/config.toml": 'theme = "demo"',
             ".claude/settings.json": '{"language":"English"}',
             ".claude/CLAUDE.md": "# Example instructions",
             ".gemini/settings.json": '{"theme":"light"}',
             ".peaceclaude/config.json": '{"appearance":{"theme_mode":"dark"}}',
             ".agents/skills/demo/SKILL.md": "# Example"}
    for name, text in files.items():
        p = source / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
    scope = ["claude", "gemini", "codex", "peaceclaude", "skill:demo"]
    versions = {source: dict(claude="2.3.0", codex="1.2.1", gemini="1.3.0", peaceclaude="0.4.0"),
                dest: dict(claude="2.1.0", peaceclaude="0.4.0")}
    with patch("kitmirror.software.probes", side_effect=lambda home, *_: versions[home]):
        a.configure(upload=scope)
        a.init(remote, offline=True)
        a.publish(a.publish()["review"])
        uploaded = a.verify("upload")
        assert uploaded["complete"]
        original = a.status()
        a.member(add=b.identity()["card"])
        b.init(remote, a.identity()["card"], offline=True)
        b.configure(download=["file:.claude/settings.json", "codex", "gemini", "peaceclaude", "skill:demo"])
        plan = b.pull(preview=True)
        assert len(plan["rows"]) == 5
        assert {app["state"] for app in plan["applications"]} == {"missing", "upgrade", "equal"}
        b.pull(confirmation=plan["review"])
        result = b.verify("download")
        assert not result["complete"]
        assert all(c["total"] == c["matched"] == 1 for c in result["checks"])
        assert not (dest / ".claude/CLAUDE.md").exists()
        assert all((dest / p).exists() for p in files if not p.endswith("CLAUDE.md"))
        state = b.status()
        for data in (original, state, plan):
            data["remote"] = "example/PeaceRelay-vault"
        return dict(original=original, state=state, uploaded=uploaded, plan=plan, result=result)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        payload = fixture(Path(temp).resolve())
        with Path(sys.argv[1]).open("x") as out:
            json.dump(payload, out)
