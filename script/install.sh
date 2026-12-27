#!/bin/bash
# Install the app, its command wrapper and the Codex skill. No pairing or uploads.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
src="${1:-$PWD/dist/KitMirror.app}"
app="$HOME/Applications/KitMirror.app"
cli="$HOME/.local/bin/kitmirror"
skill="${CODEX_HOME:-$HOME/.codex}/skills/kitmirror"
if [[ ! -d "$src" ]]; then echo '请先构建或解压 KitMirror.app' >&2; exit 1; fi
codesign --verify --deep --strict "$src"
test "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = io.kitmirror.desktop
test -s "$src/Contents/Resources/skill/SKILL.md"
test -x "$src/Contents/Resources/script/kitmirror"
for dest in "$app" "$cli" "$skill"; do
    if [[ -L "$dest" || -e "$dest" ]]; then
        echo "安装目标已存在，未覆盖。请先备份并移开原项目 $dest" >&2
        exit 2
    fi
done
mkdir -p "$HOME/Applications" "$HOME/.local/bin" "$(dirname "$skill")"
ditto "$src" "$app"
codesign --verify --strict "$app"
cat > "$cli" <<'LAUNCHER'
#!/bin/bash
exec "$HOME/Applications/KitMirror.app/Contents/Resources/script/kitmirror" "$@"
LAUNCHER
chmod 700 "$cli"
mkdir "$skill"
cp "$app/Contents/Resources/skill/SKILL.md" "$skill/SKILL.md"
"$cli" --version
echo '已安装 KitMirror、命令行和 Codex Skill，未连接仓库。'
