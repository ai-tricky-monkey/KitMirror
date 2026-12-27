#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
app="$PWD/dist/PeaceRelay.app"
if pgrep -f "^$app/Contents/MacOS/PeaceRelay( |$)" >/dev/null; then
  echo "请先退出之前启动的开发版本。" >&2
  exit 2
fi
./script/package.sh
case "$mode" in
  --debug) exec lldb "$app/Contents/MacOS/PeaceRelay" ;;
  run|--verify|--logs|--telemetry) open -n "$app" ;;
  *) exit 2 ;;
esac
case "$mode" in
  --verify) sleep 2; pgrep -x PeaceRelay >/dev/null ;;
  --logs|--telemetry) /usr/bin/log stream --info --style compact --predicate 'process == "PeaceRelay"' ;;
esac
