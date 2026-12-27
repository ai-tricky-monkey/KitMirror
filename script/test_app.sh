#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/KitMirror.app"
test -d "$app"
tmp="$(mktemp -d)"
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
PYTHONPATH="$app/Contents/Resources" python3 -B tests/ui_fixture.py "$tmp/KitMirror-demo.json"
open -n -W --env "HOME=$tmp" "$app" --args --kitmirror-smoke
test -s "$tmp/KitMirror-preview.png"
for name in preview skills scope setup upload download verification; do
  test -s "$tmp/KitMirror-$name.png"
  cp "$tmp/KitMirror-$name.png" "dist/$name.png"
done
sips -g pixelWidth -g pixelHeight dist/preview.png
