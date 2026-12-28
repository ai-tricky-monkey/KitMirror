#!/bin/bash
# Add the native app, both command names and one Skill. Never open the vault.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
upgrade=false
if [[ "${1:-}" == "--upgrade" ]]; then upgrade=true; shift; fi
src="${1:-$PWD/dist/PeaceRelay.app}"
if [[ $# == 0 && -d "$PWD/PeaceRelay.app" ]]; then src="$PWD/PeaceRelay.app"; fi
app="$HOME/Applications/PeaceRelay.app"
cli="$HOME/.local/bin/peacerelay"
alias_cli="$HOME/.local/bin/kitmirror"
skills="${CODEX_HOME:-$HOME/.codex}/skills"
skill="$skills/peacerelay"
legacy_app="$HOME/Applications/KitMirror.app"
legacy_skill="$skills/kitmirror"
if [[ ! -d "$src" ]]; then echo '请先构建或解压 PeaceRelay.app。' >&2; exit 1; fi
codesign --verify --deep --strict "$src"
test "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = io.kitmirror.desktop
test "$(plutil -extract CFBundleExecutable raw "$src/Contents/Info.plist")" = PeaceRelay
test -s "$src/Contents/Resources/skill/SKILL.md"
test -x "$src/Contents/Resources/script/peacerelay"

occupied() { [[ -L "$1" || -e "$1" ]]; }
require_free() {
    if occupied "$1"; then
        echo "安装位置已被占用，未覆盖。已有完整安装时，请先退出旧版再用 --upgrade 升级。" >&2
        exit 2
    fi
}
launcher() {
    printf '%s\n' '#!/bin/bash' 'exec "$HOME/Applications/'"$1"'.app/Contents/Resources/script/'"$2"'" "$@"'
}

old_app="$app"
old_skill="$skill"
previous_name=PeaceRelay
previous_command=peacerelay
if $upgrade; then
    if occupied "$legacy_app"; then
        require_free "$app"
        require_free "$cli"
        require_free "$skill"
        old_app="$legacy_app"
        old_skill="$legacy_skill"
        previous_name=KitMirror
        previous_command=kitmirror
    else
        require_free "$legacy_skill"
    fi
    for dest in "$old_app" "$alias_cli" "$old_skill" "$HOME/.local/bin/$previous_command"; do
        if [[ -L "$dest" || ! -e "$dest" ]]; then
            echo '需要完整的旧版安装，检测到缺失文件或链接，未作更改。' >&2
            exit 2
        fi
    done
    if ps -ax -o comm= | grep -Fx "$old_app/Contents/MacOS/$previous_name" >/dev/null ||
       pgrep -f "^$old_app/Contents/MacOS/$previous_name( |$)" >/dev/null; then
        echo "请先在菜单栏退出 $previous_name，未作更改。" >&2
        exit 2
    fi
    codesign --verify --strict --deep "$old_app"
    test "$(plutil -extract CFBundleIdentifier raw "$old_app/Contents/Info.plist")" = io.kitmirror.desktop
    test "$(plutil -extract CFBundleExecutable raw "$old_app/Contents/Info.plist")" = "$previous_name"
    if ! cmp -s "$old_skill/SKILL.md" "$old_app/Contents/Resources/skill/SKILL.md" ||
       ! cmp -s "$alias_cli" <(launcher "$previous_name" "$previous_command") ||
       ! cmp -s "$HOME/.local/bin/$previous_command" <(launcher "$previous_name" "$previous_command") ||
       [[ "$(ls -A "$old_skill")" != 'SKILL.md' || -L "$old_skill/SKILL.md" ]]; then
        echo '本地 CLI 或 Skill 已修改，保留当前安装。' >&2
        exit 2
    fi
else
    for dest in "$app" "$legacy_app" "$cli" "$alias_cli" "$skill" "$legacy_skill"; do require_free "$dest"; done
fi
mkdir -p "$HOME/Applications" "$HOME/.local/bin" "$skills"
stage=$(mktemp -d "$HOME/Applications/.peacerelay-stage.XXXXXXXX")
ditto "$src" "$stage/PeaceRelay.app"
codesign --verify --strict --deep "$stage/PeaceRelay.app"
"$stage/PeaceRelay.app/Contents/Resources/script/peacerelay" --version
launcher PeaceRelay peacerelay > "$stage/peacerelay"
cp "$stage/peacerelay" "$stage/kitmirror"
chmod 700 "$stage/peacerelay" "$stage/kitmirror"
mkdir "$stage/skill"
cp "$stage/PeaceRelay.app/Contents/Resources/skill/SKILL.md" "$stage/skill/SKILL.md"
backup=""
if $upgrade; then
    backups="$HOME/Library/Application Support/PeaceRelay/Previous"
    mkdir -p "$backups"
    backup=$(mktemp -d "$backups/backup.XXXXXXXX")
    echo "旧版本备份 $backup"
fi

# Restore only objects actually moved by this transaction.
rollback() {
    trap - ERR INT TERM
    set +e
    if [[ ! -e "$stage/skill" && -e "$skill" ]]; then mv "$skill" "$stage/failed-skill"; fi
    if [[ ! -e "$stage/kitmirror" && -e "$alias_cli" ]]; then mv "$alias_cli" "$stage/failed-kitmirror"; fi
    if [[ ! -e "$stage/peacerelay" && -e "$cli" ]]; then mv "$cli" "$stage/failed-peacerelay"; fi
    if [[ ! -e "$stage/PeaceRelay.app" && -e "$app" ]]; then mv "$app" "$stage/failed.app"; fi
    if [[ -n "$backup" ]]; then
        if [[ -e "$backup/$previous_name.app" ]]; then mv "$backup/$previous_name.app" "$old_app"; fi
        if [[ -e "$backup/kitmirror" ]]; then mv "$backup/kitmirror" "$alias_cli"; fi
        if [[ -e "$backup/peacerelay" ]]; then mv "$backup/peacerelay" "$cli"; fi
        if [[ -e "$backup/skill" ]]; then mv "$backup/skill" "$old_skill"; fi
    fi
    echo '安装没有完成。请核对原安装和备份，配置与设备密钥未更改。' >&2
    exit 1
}
trap rollback ERR INT TERM
if $upgrade; then
    mv "$old_app" "$backup/$previous_name.app"
    mv "$alias_cli" "$backup/kitmirror"
    if [[ "$previous_name" == PeaceRelay ]]; then mv "$cli" "$backup/peacerelay"; fi
    mv "$old_skill" "$backup/skill"
fi
mv "$stage/PeaceRelay.app" "$app"
mv "$stage/peacerelay" "$cli"
mv "$stage/kitmirror" "$alias_cli"
mv "$stage/skill" "$skill"
"$cli" --version
cmp "$alias_cli" "$cli"
cmp "$skill/SKILL.md" "$app/Contents/Resources/skill/SKILL.md"
trap - ERR INT TERM
rmdir "$stage"
echo '已安装 PeaceRelay、命令行和 Codex Skill。原有命令仍可使用，未改变范围或仓库连接。'
