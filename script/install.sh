#!/bin/bash
# Install the app, its command wrapper and the Codex skill. No pairing or uploads.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
upgrade=false
if [[ "${1:-}" == "--upgrade" ]]; then upgrade=true; shift; fi
src="${1:-$PWD/dist/KitMirror.app}"
if [[ $# == 0 && -d "$PWD/KitMirror.app" ]]; then src="$PWD/KitMirror.app"; fi
app="$HOME/Applications/KitMirror.app"
cli="$HOME/.local/bin/kitmirror"
skill="${CODEX_HOME:-$HOME/.codex}/skills/kitmirror"
if [[ ! -d "$src" ]]; then echo '请先构建或解压 KitMirror.app' >&2; exit 1; fi
codesign --verify --deep --strict "$src"
test "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = io.kitmirror.desktop
test -s "$src/Contents/Resources/skill/SKILL.md"
test -x "$src/Contents/Resources/script/kitmirror"
if $upgrade; then
    for dest in "$app" "$cli" "$skill"; do
        if [[ -L "$dest" || ! -e "$dest" ]]; then
            echo '需要由 KitMirror 安装器创建的完整旧版本，未作更改。' >&2
            exit 2
        fi
    done
    if pgrep -f "^$app/Contents/MacOS/KitMirror( |$)" >/dev/null; then
        echo '请先在菜单栏退出 KitMirror，未作更改。' >&2
        exit 2
    fi
    codesign --verify --strict --deep "$app"
    test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = io.kitmirror.desktop
    if ! cmp -s "$skill/SKILL.md" "$app/Contents/Resources/skill/SKILL.md" ||
       ! cmp -s "$cli" <(printf '%s\n' '#!/bin/bash' 'exec "$HOME/Applications/KitMirror.app/Contents/Resources/script/kitmirror" "$@"') ||
       [[ "$(ls -A "$skill")" != 'SKILL.md' || -L "$skill/SKILL.md" ]]; then
        echo '本地 CLI 或 Skill 已修改，保留当前安装。' >&2
        exit 2
    fi
else
    for dest in "$app" "$cli" "$skill"; do
        if [[ -L "$dest" || -e "$dest" ]]; then
            echo "安装目标已存在，未覆盖。关闭 KitMirror 后使用 --upgrade 保留旧副本并升级。" >&2
            exit 2
        fi
    done
fi
mkdir -p "$HOME/Applications" "$HOME/.local/bin" "$(dirname "$skill")"
stage=$(mktemp -d "$HOME/Applications/.kitmirror-stage.XXXXXXXX")
ditto "$src" "$stage/KitMirror.app"
codesign --verify --strict --deep "$stage/KitMirror.app"
"$stage/KitMirror.app/Contents/Resources/script/kitmirror" --version
cat > "$stage/kitmirror" <<'LAUNCHER'
#!/bin/bash
exec "$HOME/Applications/KitMirror.app/Contents/Resources/script/kitmirror" "$@"
LAUNCHER
chmod 700 "$stage/kitmirror"
mkdir "$stage/skill"
cp "$stage/KitMirror.app/Contents/Resources/skill/SKILL.md" "$stage/skill/SKILL.md"
if $upgrade; then
    backups="$HOME/Library/Application Support/KitMirror/Previous"
    mkdir -p "$backups"
    backup=$(mktemp -d "$backups/backup.XXXXXXXX")
    echo "旧版本备份 $backup"
    rollback() {
        set +e
        for name in KitMirror.app kitmirror skill; do
            case "$name" in KitMirror.app) dest="$app";; kitmirror) dest="$cli";; skill) dest="$skill";; esac
            if [[ -e "$backup/$name" ]]; then
                if [[ -e "$dest" ]]; then mv "$dest" "$stage/failed-$name"; fi
                mv "$backup/$name" "$dest"
            fi
        done
    }
    trap rollback ERR
    mv "$app" "$backup/KitMirror.app"
    mv "$cli" "$backup/kitmirror"
    mv "$skill" "$backup/skill"
fi
mv "$stage/KitMirror.app" "$app"
mv "$stage/kitmirror" "$cli"
mv "$stage/skill" "$skill"
"$cli" --version
trap - ERR
rmdir "$stage"
echo '已安装 KitMirror、命令行和 Codex Skill，未更改原有同步范围或仓库连接。'
