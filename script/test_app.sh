#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/KitMirror.app"
test -d "$app"
tmp="$(mktemp -d)"
mkdir -p "$tmp/.agents/skills/demo"
echo '# Example' > "$tmp/.agents/skills/demo/SKILL.md"
HOME="$tmp" "$app/Contents/Resources/script/kitmirror" status | python3 -c 'import sys,json; d=json.load(sys.stdin);assert not d["configured"] and any(x["id"]=="skill:demo" for x in d["catalog"])'
open -n -W --env "HOME=$tmp" "$app" --args --kitmirror-smoke
test -s "$tmp/KitMirror-preview.png"
cp "$tmp/KitMirror-preview.png" dist/preview.png
sips -g pixelWidth -g pixelHeight dist/preview.png
