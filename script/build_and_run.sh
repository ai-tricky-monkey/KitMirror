#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
app="$PWD/dist/KitMirror.app"
if pgrep -f "^$app/Contents/MacOS/KitMirror( |$)" >/dev/null; then
  osascript -e 'tell application id "io.kitmirror.desktop" to quit'
fi
./script/package.sh
case "$mode" in
  --debug) exec lldb "$app/Contents/MacOS/KitMirror" ;;
  run|--verify|--logs|--telemetry) open -n "$app" ;;
  *) exit 2 ;;
esac
case "$mode" in
  --verify) sleep 2; pgrep -x KitMirror >/dev/null ;;
  --logs|--telemetry) /usr/bin/log stream --info --style compact --predicate 'process == "KitMirror"' ;;
esac
