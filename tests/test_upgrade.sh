#!/bin/bash
# Run locally against an already verified copy of the 0.2.0 release and this build.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
legacy="$1"
test -d "$legacy/KitMirror.app"
test -d dist/PeaceRelay.app
sandbox="$(mktemp -d)"
export HOME="$sandbox" CODEX_HOME="$sandbox/.codex"
"$legacy/script/install.sh" "$legacy/KitMirror.app"
test "$("$HOME/.local/bin/kitmirror" --version)" = "KitMirror 0.2.0"
mkdir -p "$HOME/.agents/skills/demo" "$HOME/.codex"
printf '# Demo\n' >"$HOME/.agents/skills/demo/SKILL.md"
printf 'theme = "example"\n' >"$HOME/.codex/config.toml"
"$HOME/.local/bin/kitmirror" scope --upload skill:demo --download codex >"$sandbox/before.json"
"$HOME/.local/bin/kitmirror" identity >"$sandbox/device-before.json"
snapshot() {
    (cd "$HOME/.kitmirror" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort) >"$1"
}
snapshot "$sandbox/state-before"
printf '# custom script\n' >"$HOME/.local/bin/peacerelay"
if ./script/install.sh --upgrade; then echo 'Unexpected overwrite of a user command' >&2; exit 1; fi
grep -q 'custom script' "$HOME/.local/bin/peacerelay"
mv "$HOME/.local/bin/peacerelay" "$sandbox/custom-script"
cp "$HOME/.local/bin/kitmirror" "$sandbox/original"
printf '# customization\n' >>"$HOME/.local/bin/kitmirror"
if ./script/install.sh --upgrade; then echo 'Unexpected overwrite of a customized wrapper' >&2; exit 1; fi
grep -q 'customization' "$HOME/.local/bin/kitmirror"
mv "$HOME/.local/bin/kitmirror" "$sandbox/customized"
mv "$sandbox/original" "$HOME/.local/bin/kitmirror"
./script/install.sh --upgrade
snapshot "$sandbox/state-after"
cmp "$sandbox/state-before" "$sandbox/state-after"
for cmd in peacerelay kitmirror; do
    test "$("$HOME/.local/bin/$cmd" --version)" = "$(./script/peacerelay --version)"
done
"$HOME/.local/bin/peacerelay" status >"$sandbox/after.json"
"$HOME/.local/bin/peacerelay" identity >"$sandbox/device-after.json"
cmp "$sandbox/device-before.json" "$sandbox/device-after.json"
python3 - "$sandbox" <<'PY'
import json
from pathlib import Path
import sys

home = Path(sys.argv[1])
before, after = [json.loads((home / f"{phase}.json").read_bytes()) for phase in ("before", "after")]
assert before["upload"] == after["upload"] == ["skill:demo"]
assert before["download"] == after["download"] == ["codex"]
assert not after["configured"]
PY
test -f "$CODEX_HOME/skills/peacerelay/SKILL.md"
test ! -e "$CODEX_HOME/skills/kitmirror"
test ! -e "$HOME/Applications/KitMirror.app"
test -d "$HOME/Applications/PeaceRelay.app"
prev="$HOME/Library/Application Support/PeaceRelay/Previous"
test -n "$(find "$prev" -name KitMirror.app -print -quit)"
test -n "$(find "$prev" -name kitmirror -type f -print -quit)"
test -n "$(find "$prev" -name SKILL.md -print -quit)"
echo "Upgrade verified: launchers, app, Skill, backup, local identity and both saved scopes."
