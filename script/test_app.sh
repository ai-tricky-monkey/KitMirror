#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/PeaceRelay.app"
test -d "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
test "$(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist")" = PeaceRelay
test "$("$app/Contents/Resources/script/peacerelay" --version)" = "PeaceRelay $version"
# Foundation may use Darwin's per-user directory even if the shell has
# overridden TMPDIR. The signed fixture runner accepts only this same root.
native_tmp="$(getconf DARWIN_USER_TEMP_DIR)"
test -n "$native_tmp" && test -d "$native_tmp" || exit 1
tmp="$(mktemp -d "$native_tmp/peacerelay-ui.XXXXXXXX")"
python3 - <<'PY'
from pathlib import Path
from zipfile import ZipFile

expected = {"PeaceRelay/Install.command", "PeaceRelay/README.md", "PeaceRelay/script/install.sh"}
expected.update("PeaceRelay/" + str(p.relative_to("dist"))
                for p in Path("dist/PeaceRelay.app").rglob("*") if p.is_file())
with ZipFile("dist/PeaceRelay-macOS.zip") as archive:
    files = [p for p in archive.namelist() if not p.endswith("/")]
    if len(files) != len(expected) or set(files) != expected:
        raise SystemExit("Unexpected file, duplicate or missing file in the release archive")
    if any(part.startswith(".") or part == "__MACOSX" for p in files for part in p.split("/")):
        raise SystemExit("Unexpected hidden metadata in the release archive")
    if archive.testzip() is not None:
        raise SystemExit("Archive failed integrity check")
PY
ditto -x -k dist/PeaceRelay-macOS.zip "$tmp/release"
test -x "$tmp/release/PeaceRelay/Install.command"
test -x "$tmp/release/PeaceRelay/script/install.sh"
codesign --verify --deep --strict "$tmp/release/PeaceRelay/PeaceRelay.app"
mkdir -p "$tmp/.agents/skills/demo"
echo '# Example' > "$tmp/.agents/skills/demo/SKILL.md"
mkdir -p "$tmp/.codex" "$tmp/.claude"
printf 'ui_language = "English"\n' > "$tmp/.codex/config.toml"
printf '{}\n' > "$tmp/.claude/settings.json"
printf '# Example instructions\n' > "$tmp/.claude/CLAUDE.md"
for name in demo-format demo-lint notes; do
  mkdir -p "$tmp/.agents/skills/$name"
  printf '# Example\n' > "$tmp/.agents/skills/$name/SKILL.md"
done
HOME="$tmp" "$app/Contents/Resources/script/peacerelay" status | python3 -c 'import sys,json; d=json.load(sys.stdin);assert not d["configured"] and any(x["id"]=="skill:demo" for x in d["catalog"])'
HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh "$app"
HOME="$tmp" "$tmp/.local/bin/peacerelay" --version
cmp "$tmp/.local/bin/peacerelay" "$tmp/.local/bin/kitmirror"
test "$(HOME="$tmp" "$tmp/.local/bin/kitmirror" --version)" = "$(HOME="$tmp" "$tmp/.local/bin/peacerelay" --version)"
test -s "$tmp/.codex/skills/peacerelay/SKILL.md"
if HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh "$app"; then
    echo "Refused to overwrite existing install expected" >&2
    exit 1
fi
HOME="$tmp" CODEX_HOME="$tmp/.codex" "$tmp/release/PeaceRelay/script/install.sh" --upgrade
test -n "$(find "$tmp/Library/Application Support/PeaceRelay/Previous" -name 'PeaceRelay.app' -print -quit)"
printf '# local edit\n' >> "$tmp/.codex/skills/peacerelay/SKILL.md"
if HOME="$tmp" CODEX_HOME="$tmp/.codex" ./script/install.sh --upgrade "$app"; then
    echo "Expected upgrade to preserve a modified skill" >&2
    exit 1
fi
grep -q 'local edit' "$tmp/.codex/skills/peacerelay/SKILL.md"
echo "Preparing isolated two-device verification and download review"
PYTHONPATH="$app/Contents/Resources" python3 -B tests/ui_fixture.py "$tmp/PeaceRelay-demo.json"
echo "Launching signed bundle for UI checks"
open -n -W --env "TMPDIR=$native_tmp" --env "HOME=$tmp" --env "PEACERELAY_UI_FIXTURE=$tmp" "$app" --args --peacerelay-smoke &
launch=$!
for name in preview scope software scanning appearance appearance-dark theme-scanning inspector long-list skills compact empty dark overview-dark setup new-repository repository joining upload verification connected download dismissed; do
  for attempt in {1..20}; do
    if [[ -s "$tmp/PeaceRelay-$name.png" ]] || ! kill -0 "$launch" 2>/dev/null; then break; fi
    sleep 1
  done
  echo "Checking $name view"
  test -s "$tmp/PeaceRelay-$name.png"
  cp "$tmp/PeaceRelay-$name.png" "dist/$name.png"
done
echo "Waiting for preview dismissal and application shutdown"
wait "$launch"
sips -g pixelWidth -g pixelHeight dist/preview.png
