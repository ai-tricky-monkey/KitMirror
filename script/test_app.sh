#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/PeaceRelay.app"
test -d "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
test "$(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist")" = PeaceRelay
test -s "$app/Contents/Resources/SidebarIcon.png"
test "$("$app/Contents/Resources/script/peacerelay" --version)" = "PeaceRelay $version"
# Foundation may use Darwin's per-user directory even if the shell has
# overridden TMPDIR. The signed fixture runner accepts only this same root.
native_tmp="$(getconf DARWIN_USER_TEMP_DIR)"
test -n "$native_tmp" && test -d "$native_tmp" || exit 1
tmp="$(mktemp -d "${native_tmp%/}/peacerelay-ui.XXXXXXXX")"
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
# Launch the packaged executable as our own child. LaunchServices may
# report a successful open before a hosted Mac has shown the window and
# does not propagate the app's assertion failure to the calling shell.
echo "Launching signed bundle for UI checks"
TMPDIR="$native_tmp" HOME="$tmp" CODEX_HOME="$tmp/.codex" PEACERELAY_UI_FIXTURE="$tmp" \
  "$tmp/release/PeaceRelay/PeaceRelay.app/Contents/MacOS/PeaceRelay" --peacerelay-smoke -ApplePersistenceIgnoreState YES &
launch=$!
stop_fixture() {
  if [[ -n "$launch" ]] && kill -0 "$launch" 2>/dev/null; then
    kill -TERM "$launch" 2>/dev/null || true
  fi
}
trap stop_fixture EXIT
trap 'exit 1' HUP INT TERM
for name in preview scope software scanning appearance appearance-dark theme-scanning inspector long-list skills compact empty dark overview-dark setup new-repository repository joining upload verification connected download dismissed; do
  shot="$tmp/PeaceRelay-$name.png"
  echo "Checking $name view"
  for attempt in {1..45}; do
    if [[ -s "$shot" ]] || ! kill -0 "$launch" 2>/dev/null; then break; fi
    sleep 1
  done
  if [[ ! -s "$shot" ]]; then
    if kill -0 "$launch" 2>/dev/null; then
      echo "UI test timeout waiting for $name" >&2
      # Only inspect our own fixture process on a hosted runner. Never
      # publish a sample, file names, process arguments or environment.
      if [[ "${GITHUB_ACTIONS:-}" == true ]] &&
         /usr/bin/sample "$launch" 1 10 -file "$tmp/fixture.sample" >/dev/null 2>&1; then
        awk '/Call graph:/ {inside=1; next}
             inside && /Thread_/ && ++threads>1 {exit}
             inside && match($0, /(\[[[:alnum:]_.$: +()-]+\]|[[:alnum:]_.$:]+)[[:space:]]+\(in (AppKit|IconServices|SwiftUI|SwiftUICore|CoreFoundation|Foundation|PeaceRelay|LaunchServices|HIToolbox|WindowServer|SkyLight|Metal|RenderBox|QuartzCore|libdispatch.dylib|libsystem_kernel.dylib)\)/) {
                 print "UI main thread: " substr($0,RSTART,RLENGTH)
                 if (++frames == 48) exit
             }
             END {if (!frames) print "UI sample has no matching frames"}' "$tmp/fixture.sample" || true
      fi
    else
      result=0
      wait "$launch" || result=$?
      launch=""
      echo "UI test exited with status $result before $name" >&2
    fi
    exit 1
  fi
  # sips can return a successful status with "<nil>" dimensions on
  # bad input. Check the numeric values rather than comparing strings.
  sips -g pixelWidth -g pixelHeight "$shot" | awk '
    /pixelWidth:/ {w=$2+0}
    /pixelHeight:/ {h=$2+0}
    END {if (!(w>=400 && h>=300)) exit 1}' || { echo "Unreadable or undersized $name image" >&2; exit 1; }
  cp "$shot" "dist/$name.png"
done
echo "Waiting for preview dismissal and application shutdown"
wait "$launch"
launch=""
trap - EXIT
sips -g pixelWidth -g pixelHeight dist/preview.png
