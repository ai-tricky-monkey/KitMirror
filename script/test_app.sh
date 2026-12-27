#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/KitMirror.app"
test -d "$app"
tmp="$(mktemp -d)"
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile

expected = {"KitMirror/Install.command", "KitMirror/README.md", "KitMirror/script/install.sh"}
expected.update("KitMirror/" + str(p.relative_to("dist"))
                for p in Path("dist/KitMirror.app").rglob("*") if p.is_file())
with ZipFile("dist/KitMirror-macOS.zip") as archive:
    files = [p for p in archive.namelist() if not p.endswith("/")]
    if len(files) != len(expected) or set(files) != expected:
        raise SystemExit("Unexpected file, duplicate or missing file in the release archive")
    if any(part.startswith(".") or part == "__MACOSX" for p in files for part in p.split("/")):
        raise SystemExit("Unexpected hidden metadata in the release archive")
    if archive.testzip() is not None:
        raise SystemExit("Archive failed integrity check")
PY
ditto -x -k dist/KitMirror-macOS.zip "$tmp/release"
test -x "$tmp/release/KitMirror/Install.command"
test -x "$tmp/release/KitMirror/script/install.sh"
codesign --verify --deep --strict "$tmp/release/KitMirror/KitMirror.app"
mkdir -p "$tmp/.agents/skills/demo"
echo '# Example' > "$tmp/.agents/skills/demo/SKILL.md"
mkdir -p "$tmp/.codex" "$tmp/.claude"
printf 'ui_language = "English"\n' > "$tmp/.codex/config.toml"
printf '{}\n' > "$tmp/.claude/settings.json"
for name in demo-format demo-lint notes; do
  mkdir -p "$tmp/.agents/skills/$name"
  printf '# Example\n' > "$tmp/.agents/skills/$name/SKILL.md"
done
HOME="$tmp" "$app/Contents/Resources/script/kitmirror" status | python3 -c 'import sys,json; d=json.load(sys.stdin);assert not d["configured"] and any(x["id"]=="skill:demo" for x in d["catalog"])'
HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh "$app"
HOME="$tmp" "$tmp/.local/bin/kitmirror" --version
test -s "$tmp/.codex/skills/kitmirror/SKILL.md"
if HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh "$app"; then
    echo "Refused to overwrite existing install expected" >&2
    exit 1
fi
HOME="$tmp" CODEX_HOME="$tmp/.codex" "$tmp/release/KitMirror/script/install.sh" --upgrade
test -n "$(find "$tmp/Library/Application Support/KitMirror/Previous" -name 'KitMirror.app' -print -quit)"
printf '# local edit\n' >> "$tmp/.codex/skills/kitmirror/SKILL.md"
if HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh --upgrade "$app"; then
    echo "Expected upgrade to preserve a modified skill" >&2
    exit 1
fi
grep -q 'local edit' "$tmp/.codex/skills/kitmirror/SKILL.md"
echo "Preparing isolated two-device verification and download review"
PYTHONPATH="$app/Contents/Resources" python3 -B tests/ui_fixture.py "$tmp/KitMirror-demo.json"
echo "Launching signed bundle for UI checks"
open -n -W --env "HOME=$tmp" "$app" --args --kitmirror-smoke &
launch=$!
for name in preview scope software skills setup upload verification download dismissed; do
  for attempt in {1..20}; do
    if [[ -s "$tmp/KitMirror-$name.png" ]] || ! kill -0 "$launch" 2>/dev/null; then break; fi
    sleep 1
  done
  echo "Checking $name view"
  test -s "$tmp/KitMirror-$name.png"
  cp "$tmp/KitMirror-$name.png" "dist/$name.png"
done
echo "Waiting for preview dismissal and application shutdown"
wait "$launch"
sips -g pixelWidth -g pixelHeight dist/preview.png
